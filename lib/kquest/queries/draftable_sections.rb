# frozen_string_literal: true

require_relative "contracted_outline"
require_relative "section_drafts"

module Kquest
  module Queries
    # THE DRAFTABLE-SECTIONS READER (I66 `continuous-acceptance`; θ note §2.7
    # — continuous acceptance; supervisor ruling R1). ONE home of the
    # predicate "a section is DRAFTABLE": a QUESTION-kind cell of the live
    # contracted outline, under an ACTIVE chapter, carrying NO deliverable,
    # whose SUBTREE is closed — every question in it (its chain AND every
    # descendant question) has terminated: bottom-up, leaves first. The
    # landed `settled` proxy (ContractedOutline#chain_partition) is NOT this
    # predicate — it reads the chain alone (a parent reads settled while a
    # child question is still open).
    #
    # NEVER DRAFTABLE: a chapter row (never a question); a section under a
    # chapter that is not `active` (it is not being asked); a section with a
    # deliverable — drafted, escalated, accepted or bound (its loop is the
    # landed rows'); a section whose loop is ALREADY OPEN (a pending or
    # running scoped round names it). Proposed (staged) rows are not
    # sections and never block. An unplaced draft (`stage_key`) is not the
    # section's draft: the section still reads draftable and the contract's
    # UNPLACED line names the key.
    #
    # IT CONSUMES `ContractedOutline` (the tree, the closure partition) and
    # `SectionDrafts` (the draft state) and re-derives neither; NO WRITE.
    # The band rows' guard (`v_sections_to_draft`), the contract's draft
    # block and the mint's choice all read it here — never a second copy.
    # ORDER (L17): outline pre-order — the FIRST draftable section is the
    # route's choice; the count is over the WHOLE outline at the reader's
    # cap, `more:` stated honestly beside it.
    class DraftableSections
      def initialize(conn:)
        @conn = conn
      end

      # → {quest_id:, count:, sections: [{address, title, chapter, question_id, question_seq}],
      #    more:, cap:, open_loop: [addresses]}
      def call(quest_id:, user_id:, cap: ContractedOutline::OUTLINE_CAP)
        # I69 D5 — THE EMPTY COMMON PATH: one cheap SQL pre-check asks whether
        # ANY closed, undrafted, unaccepted question (filed under a chapter)
        # exists. When none does, no section can be draftable (a draftable
        # section's survivor IS such a question: its chain and its whole
        # subtree are closed, and no deliverable- or acceptance-carrying
        # draft names it) — so the reader returns the SAME empty payload
        # without building `ContractedOutline` or `SectionDrafts` at all.
        # The pre-check is deliberately a SUPERSET probe: a question it
        # admits that the full predicate would refuse (an open descendant,
        # a non-active chapter, an open-loop address, a chain member's
        # draft) costs only the full path — never a wrong payload. The
        # chapter's ACTIVE state is NOT read here (I69-R1, ruled in seat):
        # the frozen reader census (`test/db/proposal_reader_census_test.rb`)
        # refuses a new `chapters` reader outside its §S2 table, so the
        # ACTIVE half of the predicate stays the full path's own — the
        # pre-check only ever short-circuits the EMPTY common path.
        unless draftable_candidate?(quest_id)
          return {
            quest_id: quest_id,
            count: 0,
            sections: [],
            more: 0,
            cap: cap,
            open_loop: open_scoped_addresses(quest_id)
          }
        end

        # The FULL path builds the outline ONCE and passes it into
        # `SectionDrafts` (`outline:`) — the outline is consumed, never
        # re-derived, so one boundary evaluation reads it once, not twice.
        outline = ContractedOutline.new(conn: @conn).call(quest_id: quest_id, cap: cap)
        drafts = SectionDrafts.new(conn: @conn)
                                .call(quest_id: quest_id, user_id: user_id, cap: cap, outline: outline)
        draft_by_address = drafts[:sections].to_h { |c| [c[:address], c] }

        question_cells = outline[:sections].select { |c| c[:kind] == "question" }
        open_subtree = subtree_open(question_cells)
        open_loop = open_scoped_addresses(quest_id)

        rows = question_cells.select do |c|
          next false unless c[:chapter][:state] == "active"
          next false if open_subtree[c[:address]].to_i.positive?

          d = draft_by_address[c[:address]]
          d.nil? || (!d[:deliverable] && d[:state] != "accepted")
        end.reject { |c| open_loop.include?(c[:address]) }

        shown = rows.first(cap)
        {
          quest_id: quest_id,
          count: rows.size,
          sections: shown.map do |c|
            {address: c[:address], title: c[:title], chapter: c[:chapter][:position].to_s,
             question_id: c[:question_id], question_seq: c[:question_seq]}
          end,
          more: [rows.size - cap, 0].max,
          cap: cap,
          open_loop: open_loop
        }
      end

      private

      # I69 D5 (as amended by I69-R1) — THE PRE-CHECK (one statement). TRUE
      # iff some question COULD head a draftable section: a CLOSED question
      # (`v_question`, the ONE derived tree read) FILED under a chapter
      # (a map question is never a section), with NO open descendant (the
      # subtree-closure half of the predicate — the recursion propagates
      # the open set upward through non-proposed rows only, exactly the
      # walk the outline makes; `UNION`, not `UNION ALL`, so a hand-made
      # cycle terminates), and with NO draft row naming it that already
      # carries a deliverable or an acceptance (an unplaced `stage_key`
      # row names no question and never attaches). Deliberately looser
      # than the landed predicate — the chapter's ACTIVE state is read by
      # the full path alone (I69-R1: no `chapters` read here, the frozen
      # reader census refuses a new one) — so it never refuses a cell the
      # full path would admit; a TRUE here only means "read the outline".
      def draftable_candidate?(quest_id)
        sql = <<~SQL
          WITH RECURSIVE blocked(id, parent_id) AS (
              SELECT v.id, v.parent_id
              FROM v_question v
              WHERE v.quest_id = ? AND v.state = 'open'
            UNION
              SELECT p.id, p.parent_id
              FROM blocked b
              JOIN v_question p ON p.id = b.parent_id AND p.quest_id = ? AND p.state <> 'proposed'
          )
          SELECT 1
          FROM v_question v
          WHERE v.quest_id = ? AND v.state = 'closed' AND v.root_chapter_id IS NOT NULL
            AND v.id NOT IN (SELECT id FROM blocked)
            AND NOT EXISTS (
              SELECT 1 FROM section_drafts d
              WHERE d.quest_id = ? AND d.section_question_id = v.id
                AND (d.deliverable ~ '\S' OR d.accepted_at IS NOT NULL))
          LIMIT 1
        SQL
        !@conn[sql, quest_id, quest_id, quest_id, quest_id].first.nil?
      end

      # Per question cell: the count of OPEN questions in its subtree — its
      # own chain plus every descendant cell's chain. Addresses are
      # POSITIONAL (a child's is its parent's address plus a rank), so a
      # cell is c's descendant iff its own address carries c's address as a
      # dotted prefix.
      def subtree_open(cells)
        cells.to_h do |c|
          prefix = "#{c[:address]}."
          n = c[:open].to_i
          cells.each do |d|
            n += d[:open].to_i if !d.equal?(c) && d[:address].start_with?(prefix)
          end
          [c[:address], n]
        end
      end

      # The sections a PENDING or RUNNING scoped round already names (the
      # runner's `pending_scoped_addresses` shape, `running` included): a
      # section whose loop is open is carried by that round, never re-minted for.
      def open_scoped_addresses(quest_id)
        @conn[:phases].where(quest_id: quest_id, state: %w[pending running])
                      .select(Sequel.lit("result::text AS result_text")).to_a
                      .filter_map do |r|
          next unless r[:result_text]

          state = JSON.parse(r[:result_text])["section_review"]
          state["section"] if state.is_a?(Hash) && state["section"].is_a?(String)
        rescue JSON::ParserError
          nil
        end
      end
    end
  end
end

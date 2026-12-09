# frozen_string_literal: true

require_relative "contracted_outline"
require_relative "report_binding"

module Kquest
  module Queries
    # THE ONE SECTION READER (I61 `section-drafts`; BRIEF §6 L25 — the two
    # regions; θ note §7.7, §8.7). The section's state is THIS payload — the
    # writer, the binder, the contract's SECTIONS block and the tests read
    # it and nothing recomputes it (`grep -rn 'section_drafts' lib` finds the
    # table read only here, in the writer, and in the binder's
    # `bound_version_id` UPDATE — the container-grep gate's arm).
    #
    # THREE READS, NO WRITE (plus the chapters id read the composite identity
    # needs: `ContractedOutline#call`'s payload names a chapter by its
    # `position` and `title`, never its uuid — the draft row's
    # `section_chapter_id` is the `chapters.id`, so the attach map takes the
    # ids by position here): the ONE outline (`ContractedOutline` — consumed,
    # never re-derived), `v_question` by quest (the `question_seq` → id map
    # the chain-membership attach needs), `section_drafts` by quest.
    #
    # THE IDENTITY IS THE SURVIVOR'S (R2, D1): a draft row stores its
    # section's survivor `frontier_entries.id` — but it ATTACHES to a section
    # by identity, survivor OR any member of its chain — so a re-contracted
    # outline RE-ADDRESSES a draft (a fork moves the address, never the row)
    # and never orphans it. A row whose question is in NO listed section
    # rides `orphaned:` with its `question_id` — listed, never dropped.
    #
    # THE STATE (L25): ONE of `accepted` | `bound` | `drafted` | nil
    # (undrafted), precedence accepted > bound > drafted. In THIS entry
    # `accepted_at` is NULL by CHECK (ENTRY 2 owns acceptance), so a row with
    # `bound_version_id` set is `bound` and every other row is `drafted`.
    #
    # ORDER AND CAP (L17): outline pre-order, capped with an honest `more:`;
    # totals over the WHOLE outline so `more:` and the totals cannot
    # disagree; the unplaced list in `(created_at, id)` order with its own
    # cap and `unplaced_more:`.
    class SectionDrafts
      def initialize(conn:)
        @conn = conn
      end

      def call(quest_id:, user_id:, cap: ContractedOutline::OUTLINE_CAP)
        outline = ContractedOutline.new(conn: @conn).call(quest_id: quest_id)
        phase_id = @conn[:phases].where(quest_id: quest_id, kind: "synthesis")
                                 .order(Sequel.desc(:id)).get(:id)
        questions = @conn[:v_question].where(quest_id: quest_id)
                                      .select(:id, :question_seq).to_a
        seq_to_id = questions.to_h { |r| [r[:question_seq], r[:id]] }
        chapter_ids = @conn[:chapters].where(quest_id: quest_id)
                                      .select(:id, :position).to_a
                                      .to_h { |r| [r[:position], r[:id]] }
        rows = @conn[:section_drafts].where(quest_id: quest_id).to_a

        # The identity map: every question id a LISTED section can claim —
        # the survivor AND every chain member — keyed by the section's index.
        sections = outline[:sections]
        members_of = sections.map do |cell|
          seqs = cell[:kind] == "chapter" ? [] : cell[:chain].map { |s| s[:question_seq] }
          seqs.filter_map { |seq| seq_to_id[seq] }
        end
        claimed = members_of.flatten.uniq

        # ATTACH BY IDENTITY (D1): a question row attaches to the FIRST
        # section (pre-order) whose survivor OR chain member it names; a
        # chapter row attaches by the chapter's id. One row, one section.
        attached = {}
        orphaned = []
        unplaced = []
        rows.each do |row|
          if row[:stage_key]
            unplaced << row
          elsif row[:section_question_id]
            at = members_of.index { |ids| ids.include?(row[:section_question_id]) }
            at ? (attached[at] = row) : (orphaned << row)
          elsif row[:section_chapter_id]
            at = sections.index do |cell|
              cell[:kind] == "chapter" && chapter_ids[cell[:chapter][:position]] == row[:section_chapter_id]
            end
            at ? (attached[at] = row) : (orphaned << row)
          end
        end

        # `citations_resolve` — the SAME pass the binder runs (R8b): the
        # deliverable is put through `ReportBinding#bind` (no version row, the
        # quest's newest synthesis phase for the import manifest) — success
        # true, a refusal false. Computed once per DISTINCT deliverable
        # text (the same prose in two sections resolves identically).
        resolve_cache = {}
        resolve = lambda do |deliverable|
          if deliverable.nil? || deliverable.strip.empty?
            nil
          else
            resolve_cache[deliverable] ||= begin
              Kquest::Queries::ReportBinding.new(conn: @conn).bind(
                user_id: user_id, quest_id: quest_id, version_row: nil,
                phase_id: phase_id, body: deliverable
              )
              true
            rescue Kquest::Engine::Error
              false
            end
          end
        end

        cells = sections.each_with_index.map do |cell, i|
          row = attached[i]
          deliverable = row && row[:deliverable].to_s
          working = row && row[:working].to_s
          {
            address: cell[:address],
            level: cell[:level],
            kind: cell[:kind],
            title: cell[:title],
            question_id: cell[:kind] == "chapter" ? nil : seq_to_id[cell[:chain].last[:question_seq]],
            chapter_id: cell[:kind] == "chapter" ? chapter_ids[cell[:chapter][:position]] : nil,
            question_seq: cell[:kind] == "chapter" ? nil : cell[:chain].last[:question_seq],
            # The ATTACHED row's id — the survivor's OR any chain member's id
            # resolves to this cell (the identity map above), so the row id is
            # the cell's own fact, never the binder's lookup (the binder never
            # does its own question-id match: a row stored under a chain
            # member would be invisible to a survivor-id lookup). A row whose
            # question is in NO listed section stays listed as `orphaned:` and
            # is never bound.
            row_id: row && row[:id],
            state: state_of(row),
            deliverable: !deliverable.nil? && !deliverable.strip.empty?,
            working: !working.nil? && !working.strip.empty?,
            revision: row && row[:revision],
            bound_version_seq: bound_version_seq(row),
            citations_resolve: resolve.call(row && row[:deliverable])
          }
        end

        {
          quest_id: quest_id,
          cap: cap,
          more: [cells.size - cap, 0].max,
          sections: cells.first(cap),
          totals: {
            sections: cells.size,
            drafted: cells.count { |c| c[:state] == "drafted" },
            bound: cells.count { |c| c[:state] == "bound" },
            accepted: cells.count { |c| c[:state] == "accepted" },
            with_deliverable: cells.count { |c| c[:deliverable] },
            working_only: cells.count { |c| c[:working] && !c[:deliverable] },
            unplaced: unplaced.size,
            orphaned: orphaned.size
          },
          unplaced: unplaced.sort_by { |r| [r[:created_at], r[:id]] }.first(cap).map do |row|
            {
              key: row[:stage_key],
              deliverable: row[:deliverable].to_s,
              working: row[:working].to_s,
              revision: row[:revision],
              citations_resolve: resolve.call(row[:deliverable])
            }
          end,
          unplaced_more: [unplaced.size - cap, 0].max,
          orphaned: orphaned.sort_by { |r| [r[:created_at], r[:id]] }.map do |row|
            {
              question_id: row[:section_question_id],
              deliverable: row[:deliverable].to_s,
              working: row[:working].to_s,
              revision: row[:revision],
              citations_resolve: resolve.call(row[:deliverable])
            }
          end
        }
      end

      private

      # accepted > bound > drafted; nil when no row stands. `accepted_at` is
      # NULL by CHECK in THIS entry — ENTRY 2's `section_review` writes it.
      def state_of(row)
        return nil unless row
        return "accepted" if row[:accepted_at]
        return "bound" if row[:bound_version_id]

        "drafted"
      end

      def bound_version_seq(row)
        return nil unless row && row[:bound_version_id]

        @conn[:report_versions].where(id: row[:bound_version_id]).get(:version_seq)
      end
    end
  end
end

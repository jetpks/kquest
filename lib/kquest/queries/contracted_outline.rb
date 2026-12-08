# frozen_string_literal: true

require_relative "chapter_coverage"
require_relative "theta"

module Kquest
  module Queries
    # THE CONTRACTED OUTLINE (I49 `contracted-outline`; BRIEF §3's skeleton
    # bullet and §6 L22; note-20261207T0018Z §1.5/§2.6/§2.8; plan
    # `notes/plan-20261207T0112Z-v3-the-question-tree.md` ENTRY 4).
    #
    # THE LAW THIS OBJECT SERVES: the report's outline IS the question tree
    # contracted along unary chains — every chapter is a section at level 1,
    # every surviving question is a section with its dotted ADDRESS and its
    # θ, and a run of questions each holding exactly one child collapses to
    # its deepest question (the run stays visible as the section's `chain`,
    # because θ and work state keep living on the questions — only the
    # writing collapses). ONE reader computes it, at READ time, and NOTHING
    # about it is stored: no column, no table, no view, no migration. The
    # Report page and the Frontier page read this one value, so the document
    # the operator sees cannot disagree with itself (the two props are the
    # SAME object).
    #
    # TWO RULINGS ARE ENCODED HERE, and they are rulings, not defaults:
    #
    #   contraction only, no content floor (§7.3's recommendation, I49 G5).
    #   There is no per-section prose in the machine (no draft, no defect
    #   list, no acceptance — L24/L25 are arc 4's), so a "contentful heading"
    #   could only be a length heuristic over `frontier_entries.need`, and a
    #   heuristically floored outline would project differently once a need
    #   string was edited. A genuine fork of two thin questions therefore
    #   yields two headings — the tree's shape, shown honestly. What this
    #   reader owes instead of a floor is §S5's per-section NUMBER (the
    #   `settled` / `partial` / `fresh` partition), labelled as the proxy it
    #   is.
    #
    #   the address is POSITIONAL and its stability rule is stated (§S3).
    #   A chapter's address is its `position`; a question's is its parent's
    #   address plus the head's 1-based rank among its parent's children in
    #   the tree's own order (`(opened_at, id)` — the view's `question_seq`
    #   rank). It is an ADDRESS, not a heading level: `level` is derived and
    #   carried separately. Questions are append-only and `opened_at` is
    #   written once, so posing a sibling sorts AFTER its existing ones and
    #   renumbers nothing; closing a question and lengthening a chain change
    #   no address either (the address belongs to the head's rank, not the
    #   survivor's). A renumber is possible and is the rule, not a bug: a row
    #   whose `opened_at` is hand-edited, or a chapter whose `position`
    #   changes, moves the addresses after it — the same exposure the `Q<n>`
    #   alias already carries (I48). A bound report version keeps the
    #   addresses it was written against, because the written body is the
    #   frozen artefact and the version pins `quest_fingerprint`.
    #
    # WHERE THE FACTS COME FROM (never re-derived here):
    #
    #   the tree   — `v_question`, the ONE derived read of parentage (I48):
    #                parentage, the filing, state, `depth`, the inherited
    #                `root_chapter_id` and the `question_seq` rank. This
    #                object does NOT walk `frontier_entries.parent_id` and
    #                does not carry a cycle guard: the view's recursive CTE
    #                is path-guarded and seeded from `parent_id IS NULL`, so
    #                a hand-made cycle's rows have no root and are absent
    #                from the view — the walk here is over a forest and
    #                terminates by construction (S2.9).
    #   θ          — `Theta#chapters`, the ONE resolver (I47). No second θ
    #                table is read and no second resolution is written; a
    #                non-root section reads the θ in force for its BRANCH's
    #                root chapter and says `inherited: true` (there is no
    #                per-question θ column, and this iteration adds none).
    #   warrant    — `ChapterCoverage#effective_links` × `v_path_status`,
    #                tallied with `ChapterMap#rollups`' own four names. The
    #                duplication is deliberate and recorded (I49 G-notes,
    #                open question 3): `rollups` is PRIVATE and
    #                `chapter_coverage.rb` is byte-pinned by this iteration's
    #                AC8, so the tally is written once more below, naming its
    #                twin. The next iteration that touches either should
    #                extract it.
    #
    # ORDERING AND CAP (BRIEF §6 L17/L15): document order is PRE-ORDER — a
    # chapter, then its sections depth-first in sibling order — and the cap
    # truncates that pre-ordered list with an honest `more:` count, never
    # silently. `totals` is over the WHOLE outline, so `more:` and the
    # totals cannot disagree.
    class ContractedOutline
      # The L15 cap. A constant, not a config key (the
      # `QuestionTree::TREE_CAP` precedent): the outline is a document, and a
      # document's length is a fact about the reader, not about the quest —
      # so no seed moves with it. A caller may pass a smaller `cap:`
      # (the proofs do), and the payload echoes the cap it actually applied.
      OUTLINE_CAP = 200

      # THE STAGED ROWS' cap (I59 §S1.6 — the successor of the private
      # `staged_rows`, now a PUBLIC read: `{rows:, more:}` with the honest
      # `more`). A constant beside `OUTLINE_CAP` for the same reason: the
      # staged list is a document a page renders, not a config value.
      STAGED_CAP = 200

      # The §S5.5 labels — FROZEN SENTENCES, rendered verbatim by the pages
      # (the house law: the server says the words, the page detects nothing).
      # Every one names what its number IS and, where it is a proxy, who owns
      # the real thing — so the page cannot render a number without its
      # limit.
      LABELS = {
        sections: "each surviving question is a section — the question tree with every unary " \
                  "chain contracted to its deepest question (BRIEF §6 L22)",
        coverage: "a section's content is the closure state of its own questions on the graph " \
                  "(frontier_entries.state): settled = every question closed, partial = some, " \
                  "fresh = none — a question-graph PROXY for per-section acceptance, which is " \
                  "V4's (BRIEF §6 L24), not a draft count",
        warrant: "claim-level warrant rides at the CHAPTER: a claim attaches to a chapter " \
                 "(claims.built_for_chapter_id, chapter_claims), never to a question — a " \
                 "per-section claim count would be a fabrication until V4 gives sections their " \
                 "own state",
        map: "questions whose branch stands beside no chapter are the map (BRIEF §3) — not " \
             "owed, and not sections"
      }.freeze

      # The chapter warrant's empty shape (a chapter with no claims) — the
      # `rollups` convention, four zero counters, never nil.
      EMPTY_WARRANT = {claims: 0, terminal: 0, path_closed: 0, open: 0}.freeze

      def initialize(conn:)
        @conn = conn
      end

      # §S1.3's payload, field for field, computed at read time. One Hash:
      # the document in pre-order (capped), the honest overflow, the totals
      # over the whole outline, the map's count, and the frozen labels.
      def call(quest_id:, cap: OUTLINE_CAP)
        # A STAGED ROW IS NOT A SECTION (§S2 row 1; note §2.8, BRIEF §6 L3):
        # a proposed chapter is not a section and a proposed question is not
        # walked, so neither contributes a node, a survivor or a TOTAL. This
        # is the reader the report's every number comes from, which is why the
        # exclusion is here and not in a caller.
        rows = @conn[:v_question].where(quest_id: quest_id).exclude(state: "proposed").to_a
        chapters = @conn[:chapters].where(quest_id: quest_id).exclude(state: "proposed")
                          .order(:position).to_a
        thetas = Kquest::Queries::Theta.new(conn: @conn).chapters(quest_id: quest_id)
        theta_by_chapter = thetas.to_h { |t| [t[:id], t] }
        warrant_by_chapter = warrant_tally(quest_id)

        # The forest, indexed once: a question's children in the tree's own
        # order (`question_seq` IS the rank by (opened_at, id) — the view
        # computed it, so the reader reads the rank instead of re-comparing
        # timestamps), and the root-level questions by the chapter they were
        # FILED beside (`chapter_id` — the filing relation, never an
        # expansion edge, which is why a chapter with one question is a
        # chapter plus a section and never a two-question chain).
        children = rows.reject { |r| r[:parent_id].nil? }
                       .group_by { |r| r[:parent_id] }
                       .transform_values { |rs| rs.sort_by { |r| r[:question_seq] } }
        filed = rows.select { |r| r[:parent_id].nil? }.group_by { |r| r[:chapter_id] }

        sections = chapters.flat_map do |chapter|
          theta_row = theta_by_chapter.fetch(chapter[:id])
          facts = chapter_facts(chapter)
          # A chapter is ALWAYS a section — level 1, its own title, its
          # position as its address — because the chapter is the operator's
          # root: contracting a root into its only child would delete the
          # scope's own name from the outline (G4).
          below = filed.fetch(chapter[:id], []).each_with_index.flat_map do |head, i|
            build_section(head, address: "#{facts[:position]}.#{i + 1}", level: 2,
                                parent_address: facts[:position].to_s, chapter: facts,
                                theta_row: theta_row, children: children)
          end
          [{address: facts[:position].to_s, level: 1, parent_address: nil,
            kind: "chapter", title: chapter[:title], chapter: facts,
            chain: [], section: chapter_partition(below), open: 0, closed: 0,
            theta: theta_cell(theta_row, inherited: theta_row[:inherited]),
            warrant: warrant_by_chapter.fetch(chapter[:id], EMPTY_WARRANT)}] + below
        end

        {
          quest_id: quest_id,
          cap: cap,
          sections: sections.first(cap),
          more: [sections.size - cap, 0].max,
          totals: totals(sections),
          # A STAGED ROW IS NOT A SECTION (I51 `briefing-pen` §S5.1; note §2.8)
          # — so it rides BESIDE the document, in its own key, and every landed
          # number above stays byte-identical (the identity is AC8's gate). The
          # briefing page renders these under "staged — not scope yet", with
          # Accept/Reject; the report tab and the frontier panel ignore the key.
          staged: staged(quest_id:).fetch(:rows),
          # The map is a state of QUESTIONS, not a synonym for them (BRIEF
          # §3): a branch whose root stands beside no chapter. Never a
          # section, and never owed.
          map: {open: rows.count { |r| r[:root_chapter_id].nil? && r[:state] == "open" }},
          label: LABELS
        }
      end


      # ── the staged rows (I59 §S1.6) ───────────────────────────────────

      # THE STAGED ROWS — `proposed` CHAPTERS in `position` order (their
      # landed keys, plus `kind: "chapter"`, the resolved θ cell, and the
      # staging cell) THEN the `proposed` QUESTIONS in `question_seq` order
      # (the alias rank: every review cell the console's door and the pen's
      # listing render, every cell the SERVER's). PUBLIC: `{rows:, more:}`
      # with the honest `more` (STAGED_CAP).
      #
      # THE COUNT IS NEVER TAKEN HERE (I56's ONE count reader,
      # `Queries::StagedProposals#count`): this file LISTS proposed rows —
      # chapters and questions — and counts nothing. The Frontier page's
      # `staged_total` and the console's `proposals.total` read the count
      # reader; `rows.size + more` equals it by construction, which the
      # props proof asserts.
      #
      # `v_question` carries NO `created_at`, so a staged question's `at` is
      # read from `frontier_entries.created_at` by id — one query — and its
      # `phase` cell is the spawning phase's `"<kind> r<n>"` (nil when the
      # phase row is gone). The θ of a staged question is its BRANCH's
      # resolved cell — the root chapter's, or the quest's for a map root —
      # inherited, said so (`set_on`), through the ONE resolver (I47).
      def staged(quest_id:, cap: STAGED_CAP)
        chapters = @conn[:chapters].where(quest_id: quest_id, state: "proposed")
                                   .order(:position).to_a
        questions = @conn[:v_question].where(quest_id: quest_id, state: "proposed")
                                      .order(Sequel[:v_question][:question_seq]).to_a
        rows = staged_chapter_rows(chapters, quest_id) + staged_question_rows(questions, quest_id)
        {rows: rows.first(cap), more: [rows.size - cap, 0].max}
      end

      private

      # The chapter rows: the LANDED keys byte-identical (position, title,
      # intent, state, expansion) plus `kind`, the resolved θ cell, and the
      # staging cell (`phase:` nil — a chapter has no phase row).
      def staged_chapter_rows(chapters, quest_id)
        theta_by_id = Kquest::Queries::Theta.new(conn: @conn)
                                           .chapters(quest_id: quest_id, include_proposed: true)
                                           .to_h { |t| [t.fetch(:id), t] }
        chapters.map do |c|
          theta = theta_by_id.fetch(c.fetch(:id))
          {position: c.fetch(:position), title: c.fetch(:title), intent: c[:intent],
           state: c.fetch(:state),
           expansion: c[:expansion_kind] && {kind: c.fetch(:expansion_kind),
                                             set_by: c.fetch(:expansion_set_by),
                                             reason: c.fetch(:expansion_reason)},
           kind: "chapter",
           theta: theta_cell(theta, inherited: theta[:inherited]),
           staged: {phase: nil, at: c.fetch(:created_at)}}
        end
      end

      # The question rows: the alias rank first (the review order the console
      # renders), then every cell the server holds — the parent edge, the
      # filing, the inherited θ, the stance with its setter, the staging cell.
      def staged_question_rows(questions, quest_id)
        # The parent edge is the parent QUESTION whatever its state (§S1.6;
        # §S2.2 renders "under Q<a> — <need>"), so the index is taken over the
        # in-scope parents of these staged rows — by id, through v_question —
        # never from the staged list alone, where an open parent is absent.
        parent_ids = questions.filter_map { |r| r[:parent_id] }.uniq
        by_id = parent_ids.empty? ? {} : @conn[:v_question].where(quest_id: quest_id, id: parent_ids)
                                          .select(:id, :question_seq, :need)
                                          .to_h { |r| [r.fetch(:id), r] }
        stage_cells = stage_cells(quest_id, questions.map { |r| r.fetch(:id) })
        thetas = Kquest::Queries::Theta.new(conn: @conn)
        quest_theta = thetas.quest(quest_id: quest_id)
        theta_by_chapter = thetas.chapters(quest_id: quest_id, include_proposed: true)
                                 .to_h { |t| [t.fetch(:id), t] }
        questions.map do |r|
          parent = r[:parent_id] && by_id.fetch(r[:parent_id], nil)
          theta_row = if r[:root_chapter_id]
                        theta_by_chapter.fetch(r[:root_chapter_id])
                      else
                        {theta: quest_theta.fetch(:theta), set_by: quest_theta.fetch(:set_by),
                         reason: quest_theta.fetch(:reason), inherited: true}
                      end
          {
            kind: "question",
            question_seq: r.fetch(:question_seq),
            need: r.fetch(:need),
            state: r.fetch(:state),
            on_map: r[:root_chapter_id].nil?,
            parent: parent && {question_seq: parent.fetch(:question_seq), need: parent.fetch(:need)},
            chapter: r[:root_chapter_id] &&
                     {position: r[:root_chapter_position], title: r[:root_chapter_title]},
            theta: theta_cell(theta_row, inherited: true),
            expansion: r[:expansion_kind] && {kind: r.fetch(:expansion_kind),
                                              set_by: r.fetch(:expansion_set_by),
                                              reason: r.fetch(:expansion_reason)},
            staged: stage_cells.fetch(r.fetch(:id))
          }
        end
      end

      # The staging cell: `frontier_entries.created_at` BY ID (the view names
      # no `created_at`) and the spawning phase's `"<kind> r<n>"`.
      def stage_cells(quest_id, ids)
        return {} if ids.empty?

        rows = @conn[:frontier_entries].where(quest_id: quest_id, id: ids)
                                       .select(:id, :created_at, :spawned_by_phase_id).to_a
        phase_by_id = @conn[:phases].where(id: rows.map { |r| r.fetch(:spawned_by_phase_id) })
                                    .select(:id, :kind, :round_no)
                                    .to_h { |p| [p.fetch(:id), "#{p.fetch(:kind)} r#{p.fetch(:round_no)}"] }
        rows.to_h do |r|
          [r.fetch(:id), {phase: phase_by_id.fetch(r.fetch(:spawned_by_phase_id), nil),
                          at: r.fetch(:created_at)}]
        end
      end

      # A section from its head: the unary run below it, the survivor (the
      # run's deepest question — the section's title), and then the
      # survivor's children, each of which BEGINS a section at the next
      # level. Returns the cells in pre-order (this section, then its
      # subtree).
      def build_section(head, address:, level:, parent_address:, chapter:, theta_row:, children:)
        chain = unary_run(head, children)
        survivor = chain.last
        below = children.fetch(survivor[:id], []).each_with_index.flat_map do |kid, i|
          build_section(kid, address: "#{address}.#{i + 1}", level: level + 1,
                              parent_address: address, chapter: chapter, theta_row: theta_row,
                              children: children)
        end
        cell = {
          address: address, level: level, parent_address: parent_address, kind: "question",
          title: survivor[:need],
          chapter: chapter,
          chain: chain.map { |r| chain_step(r) },
          section: nil,
          open: chain.count { |r| r[:state] == "open" },
          closed: chain.count { |r| r[:state] != "open" },
          # θ is never stored on a non-root question (there is no such
          # column): a question section always reports its branch's root
          # chapter's resolution, and `set_on` says whose value it is.
          theta: theta_cell(theta_row, inherited: true),
          warrant: nil
        }
        cell[:section] = chain_partition(chain)
        [cell] + below
      end

      # S2.4's unary run: walk down while the current question has EXACTLY
      # one child; the first question with zero or two-or-more children is
      # the survivor. A head with zero or ≥2 children is its own survivor.
      # Termination is the view's (see the header): parenthood inside
      # `v_question` is a forest, so every step descends to a fresh row.
      def unary_run(head, children)
        chain = [head]
        loop do
          kids = children.fetch(chain.last[:id], [])
          break unless kids.size == 1

          chain << kids.first
        end
        chain
      end

      # One chain step: the question's own address material, root→deepest.
      # `expansion_kind` is the edge that created it — nil for a root-level
      # question, whose position is its FILING, not a stance.
      def chain_step(row)
        {question_seq: row[:question_seq], state: row[:state], depth: row[:depth],
         expansion_kind: row[:expansion_kind]}
      end

      # A section's number over its OWN chain (S5.2): settled = every
      # question closed, fresh = none closed, partial = some. This is the
      # question-graph PROXY — a claim attaches to a chapter, never to a
      # question (G6), so it is the only per-section signal the machine
      # holds, and the label says so.
      def chain_partition(chain)
        closed = chain.count { |r| r[:state] != "open" }
        return "settled" if closed == chain.size
        return "fresh" if closed.zero?

        "partial"
      end

      # A chapter's number (S5.2): decided by the sections BELOW it — every
      # one settled ⇒ settled, every one fresh ⇒ fresh, else partial; a
      # chapter with nothing below it is fresh. A single fold over the values
      # the one descent already produced (no second walk).
      def chapter_partition(below)
        return "fresh" if below.empty?

        values = below.map { |cell| cell[:section] }
        return "settled" if values.all?("settled")
        return "fresh" if values.all?("fresh")

        "partial"
      end

      # A section's θ with its provenance (S4), resolved through the ONE
      # resolver. `set_on` is `Theta#chapters`' `inherited` flag reversed —
      # whose row carries the value. `inherited` is false only for a chapter
      # section whose own row holds the override; every question section is
      # inherited (no per-question θ exists).
      def theta_cell(row, inherited:)
        {value: row[:theta], set_by: row[:set_by], reason: row[:reason],
         set_on: row[:inherited] ? "quest" : "chapter", inherited: inherited}
      end

      # The branch's root chapter as every section of it renders it (a
      # descent inherits this from the view's `root_chapter_id`; a
      # root-level question IS it).
      def chapter_facts(chapter)
        {position: chapter[:position], title: chapter[:title], state: chapter[:state]}
      end

      # S5.4's totals: `sections` / `settled` / `partial` / `fresh` over the
      # WHOLE outline; `owed` (partial + fresh), `with_content` (partial +
      # settled) and `out_of_scope` over the chapters' OWN state — L3's
      # predicate ("what is owed is derived from the ACTIVE chapters"), the
      # one `ChapterCoverage#unbuilt` reads. A chapter section is scoped by
      # its own chapter's state like every section of that chapter: an
      # active chapter with nothing below it is `fresh`, and it IS owed —
      # that is the same fact the `v_unbuilt_chapters` guard states.
      def totals(sections)
        active = sections.select { |s| s[:chapter][:state] == "active" }
        {
          sections: sections.size,
          settled: sections.count { |s| s[:section] == "settled" },
          partial: sections.count { |s| s[:section] == "partial" },
          fresh: sections.count { |s| s[:section] == "fresh" },
          owed: active.count { |s| s[:section] != "settled" },
          with_content: active.count { |s| s[:section] != "fresh" },
          out_of_scope: sections.size - active.size
        }
      end

      # S5.3's chapter warrant: the EFFECTIVE association
      # (`ChapterCoverage#effective_links` — `chapter_claims ∪ built_for`)
      # joined to `v_path_status` and tallied with `ChapterMap#rollups`' own
      # four names (THE TWIN: `lib/kquest/queries/chapter_map.rb`'s private
      # `#rollups`, deliberately duplicated — see the header). `claims` is
      # the effective size; `terminal` counts `has_terminal`; `path_closed`
      # counts `path_closed`; `open` counts neither.
      def warrant_tally(quest_id)
        effective = Kquest::Queries::ChapterCoverage.new(conn: @conn).effective_links(quest_id: quest_id)
        return {} if effective.empty?

        status = @conn[:v_path_status].where(claim_id: effective.map { |l| l[:claim_id] }.uniq)
                                      .select(:claim_id, :has_terminal, :path_closed)
                                      .to_h { |r| [r[:claim_id], r] }
        effective.group_by { |l| l[:chapter_id] }.transform_values do |links|
          tally = EMPTY_WARRANT.dup
          links.each do |link|
            ps = status.fetch(link[:claim_id])
            tally[:claims] += 1
            tally[:terminal] += 1 if ps[:has_terminal]
            tally[:path_closed] += 1 if ps[:path_closed]
            tally[:open] += 1 unless ps[:has_terminal] || ps[:path_closed]
          end
          tally
        end
      end
    end
  end
end

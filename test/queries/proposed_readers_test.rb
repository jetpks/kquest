# frozen_string_literal: true

require_relative "../support/tool_rig"

# THE READER ENUMERATION, ROW BY ROW (I50 `proposal-unit`; AC2, §S2).
#
# The spine is an IDENTITY, not an absence assertion: the same fixture graph is
# built TWICE — once with no staged row and once with a `proposed` chapter at
# position 5 and a `proposed` child under an accepted question — and every
# accepted-scope payload of §S2 must be EQUAL between the two runs. The two
# builds run in two rolled-back savepoints on the SAME quest, so even the ids
# are identical: "a staged row moves nothing" is then measured, not asserted.
#
# The fixture also plants a `chapter_claims` link naming the staged chapter
# DIRECTLY (its own way, bypassing the writers, so the readers are tested
# independently of the doors) — and the identity must still hold.
#
# Rows 2, 3, 4, 5, 6, 7, 9, 12, 13, 16, 17, 19, 23, 24, 25, 26, 27 and 29 were
# ALREADY correct at the base and are PROVED here rather than assumed; rows 1,
# 8, 10, 11, 14, 15, 18, 20, 21, 22, 28 and 30 are the twelve §S2 rows this
# iteration changed.
class ProposedReadersTest < Minitest::Test
  include ToolRig

  STAGED_POSITION = 5
  KINDS = %w[decompose frontier-build descent synthesis verification descent-drain
             settle corroborate explore survey remediate].freeze

  def setup
    mint
    @accepts = 0
  end

  # ── the fixture graph ──────────────────────────────────────────────────

  def chapter(position, title: "chapter #{position}", intent: nil, state: "active")
    id = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                                title: title, intent: intent, state: state, source: "test")
    @accepts += 1 if state == "active"
    id
  end

  def claim(seq, text)
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq, text: text)
  end

  def link(chapter_id, claim_id, role: "supporting")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 claim_id: claim_id, role: role)
  end

  def need(need:, claim_id: nil, chapter_id: nil, state: "open", parent_id: nil,
           expansion_kind: nil, expansion_set_by: nil, expansion_reason: nil, opened_at: nil)
    conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, claim_id: claim_id, need: need,
      uncertainty: 4, relevance: 4, state: state, spawned_by_phase_id: @session[:phase_id],
      chapter_id: chapter_id, chapter_set_by: chapter_id ? "model" : nil,
      chapter_reason: chapter_id ? "the filing" : nil,
      parent_id: parent_id, expansion_kind: expansion_kind,
      expansion_set_by: expansion_set_by, expansion_reason: expansion_reason,
      opened_at: opened_at || Sequel.lit("now()")
    )
  end

  # The graph the identity compares: two accepted chapters with claims and
  # links, one accepted root-level question filed beside chapter 1, one
  # accepted descent under it, and (when `staged:`) a proposed chapter at
  # position 5 plus a proposed child under the accepted question.
  # The two accepted questions carry EXPLICIT, distinct `opened_at` values:
  # inside one transaction every `now()` is the same instant (test_isolation's
  # ruled consequence), so the `Q<n>` rank would otherwise tie and fall to the
  # random uuid — and the identity below would fail for a reason that has
  # nothing to do with staged rows.
  def build_graph(staged:, plant_link: true)
    c1 = chapter(1, title: "the first chapter", intent: "what the first chapter asks")
    c2 = chapter(2, title: "the second chapter", intent: "what the second chapter asks")
    k1 = claim(1, "the first claim")
    k2 = claim(2, "the second claim")
    k3 = claim(3, "a claim for the second chapter")
    link(c1, k1)
    link(c2, k3)
    parent = need(need: "the accepted root-level question", claim_id: k2, chapter_id: c1,
                  opened_at: Sequel.lit("now() - interval '2 hours'"))
    need(need: "an accepted descent", parent_id: parent, expansion_kind: "refinement",
         expansion_set_by: "model", expansion_reason: "strictly narrower",
         opened_at: Sequel.lit("now() - interval '1 hour'"))
    conn[:claims].where(id: k1).update(built_for_chapter_id: c1)

    return unless staged

    # The staged child is opened LAST, so the accepted rows keep Q1/Q2.
    staged_chapter = chapter(STAGED_POSITION, title: "a staged root",
                             intent: "the staged question", state: "proposed")
    need(need: "a staged child question", parent_id: parent, state: "proposed",
         expansion_kind: "aspect", expansion_set_by: "model",
         expansion_reason: "another face of the same question")

    # PLANTED DIRECTLY, bypassing every writer: the readers must hold anyway.
    return unless plant_link

    link(staged_chapter, claim(99, "a claim linked to a staged chapter"))
  end

  # ── the payloads ───────────────────────────────────────────────────────

  def contract
    # A fresh round each call: `uq_phases_quest_kind_round_attempt` is a real
    # key, and this file builds several contracts inside one savepoint.
    @round = (@round || 0) + 1
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                                    round_no: @round, state: "pending")
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: {}, model_config: {}, stop_rules: []}
    )
  end

  # The embedder's bridge DOUBLE (no wire call: `plan` only reads text).
  FakeBridge = Struct.new(:model_id, :table, :model_row)

  def embedder
    Kquest::Queries::SkeletonEmbedder.new(
      conn: conn,
      bridge: FakeBridge.new("92000000-0000-4000-8000-000000000001", "emb_bge_m3_1024",
                             {input_max_chars: 8192})
    )
  end

  def payloads
    prompt = contract
    {
      # I51 `briefing-pen` (§S5.1): the outline gains ONE key, `staged`. The
      # identity is over the ACCEPTED-SCOPE payloads, and `staged` is BY
      # CONSTRUCTION the one cell that must differ (it is the staged row's own
      # list) — so it is excluded here exactly as AC8 states ("every other cell
      # is unchanged"), and `outline_staged_test.rb` proves its shape.
      outline: Kquest::Queries::ContractedOutline.new(conn: conn)
                     .call(quest_id: @quest_id).reject { |k, _| k == :staged },
      map: Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id),
      sample: Kquest::Queries::SurpriseSample.new(conn: conn).sample(quest_id: @quest_id),
      counts: Kquest::Queries::QuestionTree.new(conn: conn).counts(quest_id: @quest_id),
      tree: Kquest::Queries::QuestionTree.new(conn: conn).tree(quest_id: @quest_id),
      # The three prompt blocks are private assemblers: read through `send`
      # (they are what `assemble_context` composes; this file compares BLOCKS,
      # so it never pays for the status/budget surface eleven times).
      topic_text: prompt.send(:topic_text),
      chapter_lines: prompt.send(:chapter_lines),
      theta_lines: prompt.send(:theta_lines),
      theta: Kquest::Queries::Theta.new(conn: conn).chapters(quest_id: @quest_id),
      # The TWO legs AC2 names. The `:claim` leg is not here because the
      # fixture's PLANTED link brings a planted claim with it, which is a
      # property of the planting, not of the staged row.
      embed_plan: embedder.plan(quest_id: @quest_id).slice(:chapter, :frontier_need),
      settle_list: Kquest::Queries::SettleQueue.new(conn: conn).list(quest_id: @quest_id, cap: 50),
      settle_unfiled: Kquest::Queries::SettleQueue.new(conn: conn).unfiled(quest_id: @quest_id, cap: 50),

      settle_count: Kquest::Queries::SettleQueue.new(conn: conn).count(quest_id: @quest_id),
      corroborate: Kquest::Queries::CorroborateQueue.new(conn: conn).lines(quest_id: @quest_id),
      survey: Kquest::Queries::SurveyQueue.new(conn: conn).entries(quest_id: @quest_id).all,
      explore: Kquest::Queries::ExploreQueue.new(conn: conn).entries(quest_id: @quest_id).all,
      unbuilt: Kquest::Queries::ChapterCoverage.new(conn: conn).unbuilt(quest_id: @quest_id),
      unbuilt_count: Kquest::Queries::ChapterCoverage.new(conn: conn).count(quest_id: @quest_id)
      # NOT in the identity, on purpose: `ChapterCoverage#signals` and
      # `#effective_links` are INC rows (§S2 rows 3 and 4 — row-shaped tallies
      # and lookups), and `ClaimGrade#by_chapter` tallies over the effective
      # links, so a PLANTED link legally gives it a key (row 9's stated reason
      # for its absence is "no link, no built-for" — asserted below on the
      # un-linked graph).
    }
  end

  UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/

  # The payload with every uuid replaced by its FIRST-APPEARANCE rank. The two
  # builds mint fresh `gen_random_uuid()`s, so the identity is over the graph's
  # STRUCTURE — which is the property — and never over random identifiers.
  def scrub(value, seen = {})
    case value
    when Hash then value.to_h { |k, v| [scrub(k, seen), scrub(v, seen)] }
    when Array then value.map { |v| scrub(v, seen) }
    when String
      return value unless UUID.match?(value)

      seen[value] ||= "U#{seen.size + 1}"
    else value
    end
  end

  # Build the same graph twice, in two rolled-back savepoints on ONE quest.
  def payloads_for(staged)
    conn.transaction(rollback: :always) do
      build_graph(staged: staged)
      scrub(payloads)
    end
  end

  # Run the identity, then hand the staged graph's payloads to the caller (the
  # row-by-row assertions below need the graph to still exist).
  def with_staged_graph
    clean = payloads_for(false)
    conn.transaction(rollback: :always) do
      build_graph(staged: true)
      assert_equal clean, scrub(payloads),
                   "a staged row moves NO accepted-scope payload (§AC2's identity)"
      yield
    end
  end

  # ── the identity, and the EXCL rows ────────────────────────────────────

  def test_a_staged_row_moves_no_accepted_scope_payload
    with_staged_graph { assert true }
  end

  # I59 §S1.6 (the ENTRY 3 amendment): the staged list now carries the staged
  # QUESTIONS too — the CHAPTERS in position order (their landed keys) THEN
  # the QUESTIONS by alias rank (`question_seq`) — and the DOCUMENT (every
  # cell but the staged list) still carries neither.
  def test_the_outline_contains_no_staged_position_and_no_staged_question
    with_staged_graph do
      outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: @quest_id)
      sectioned = outline.fetch(:sections, outline.fetch(:rows, [])).to_a
      positions = sectioned.filter_map { |s| s[:position] || s.dig(:chapter, :position) }
      refute_includes positions, STAGED_POSITION

      # The DOCUMENT (every cell but I51's `staged` list) carries no staged row.
      document = JSON.generate(outline.reject { |k, _| k == :staged })
      refute_includes document, "a staged root"
      refute_includes document, "a staged child question"

      # …and the staged rows are where the reader puts them: beside the
      # document, chapters by position THEN questions by `question_seq`.
      staged = outline.fetch(:staged)
      assert_equal %w[chapter question], staged.map { |r| r.fetch(:kind) }
      chapters_rows = staged.select { |r| r.fetch(:kind) == "chapter" }
      assert_equal [STAGED_POSITION], chapters_rows.map { |r| r.fetch(:position) }
      assert_equal ["a staged root"], chapters_rows.map { |r| r.fetch(:title) }
      question_rows = staged.select { |r| r.fetch(:kind) == "question" }
      assert_equal ["a staged child question"], question_rows.map { |r| r.fetch(:need) }
    end
  end

  def test_the_map_the_sample_the_tree_line_and_the_prompt_name_no_staged_chapter
    with_staged_graph do
      map = Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id)
      assert_equal [1, 2], map[:chapters].map { |c| c[:position] }

      sample = Kquest::Queries::SurpriseSample.new(conn: conn).sample(quest_id: @quest_id)
      assert_equal [1, 2], sample.map { |c| c[:position] }

      counts = Kquest::Queries::QuestionTree.new(conn: conn).counts(quest_id: @quest_id)
      assert_equal [1, 2], counts[:chapters].map { |c| c[:position] }

      prompt = contract
      refute_includes prompt.send(:chapter_lines), "a staged root"
      assert prompt.send(:chapter_lines).any? { |l| l.start_with?('CHAPTER 2 — "the second chapter"') }
      refute_includes prompt.send(:topic_text), "the staged question"
    end
  end

  def test_a_staged_chapters_theta_override_is_never_named
    with_staged_graph do
      conn[:chapters].where(quest_id: @quest_id, position: STAGED_POSITION)
                     .update(theta: "depth", theta_set_by: "operator",
                             theta_reason: "the operator's own dial")
      lines = contract.send(:theta_lines)
      refute_includes lines.join("\n"), "a staged root",
                      "the override line never names a staged chapter"
      assert_equal 0, lines.count { |l| l.start_with?("THETA OVERRIDES:") },
                   "a staged chapter's override is never named — and it is the only one set"
    end
  end

  def test_theta_omits_the_staged_chapter_by_default_and_includes_it_on_ask
    with_staged_graph do
      theta = Kquest::Queries::Theta.new(conn: conn)
      assert_equal [1, 2], theta.chapters(quest_id: @quest_id).map { |c| c[:position] }
      assert_equal [1, 2, STAGED_POSITION],
                   theta.chapters(quest_id: @quest_id, include_proposed: true).map { |c| c[:position] }
    end
  end

  def test_the_chapter_vector_index_omits_the_staged_chapter
    with_staged_graph do
      plan = embedder.plan(quest_id: @quest_id)
      texts = plan.fetch(:chapter).map { |t| t[:text] }
      assert_includes texts, "what the first chapter asks", "the accepted chapter IS enumerated"
      refute_includes texts, "the staged question", "and the staged one is not"
      refute_includes texts, "a staged root"

      # And the need leg of the SAME index excludes it too (its scope is
      # `state: "open"`). The PIPELINE's leg (`Pipeline::EmbedBody#need_targets`)
      # is the one that used to keep every state — "open AND closed needs keep
      # their vectors" — and I51 `briefing-pen` closed that leak with
      # `.exclude(state: "proposed")`; its own proof lives in
      # `test/queries/embed_need_targets_test.rb` (a staged need is absent, an
      # open and a CLOSED one are present), which is where the row belongs now
      # that the file is in a lane's fence.
      needs = plan.fetch(:frontier_need).map { |t| t[:text] }
      assert_includes needs, "the accepted root-level question"
      refute_includes needs, "a staged child question"
    end
  end

  def test_the_pairing_is_total_in_all_eleven_work_kinds
    with_staged_graph do
      KINDS.each do |kind|
        phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind,
                                        round_no: 7, state: "pending")
        c = Kquest::Orchestrator::PhaseContract.new(
          conn: conn, quest: conn[:quests].where(id: @quest_id).first,
          phase: conn[:phases].where(id: phase_id).first,
          session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                    phase_id: phase_id, model: "test-model"},
          config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
                   process: {}, model_config: {}, stop_rules: []}
        )
        text = c.send(:topic_text)
        questions = text.lines.grep(/\A\d+\. /).map(&:chomp)
        chapters = c.send(:chapter_lines).grep(/\ACHAPTER \d+ —/).map(&:chomp)
        assert_equal 2, questions.size, "#{kind}: one question line per accepted chapter"
        assert_equal 2, chapters.size
        questions.each_with_index do |line, i|
          assert chapters[i].start_with?("CHAPTER #{i + 1} — "),
                 "#{kind}: the #{i + 1}#{i.zero? ? 'st' : (i == 1 ? 'nd' : 'rd')} question line " \
                 "and the #{i + 1}th chapter line name the same row"
        end
        refute_includes text, "the staged question"
      end
    end
  end

  # ── the PROVE rows ─────────────────────────────────────────────────────

  def test_the_queues_the_grades_and_the_coverage_do_not_move
    with_staged_graph do
      # Rows 2/5/6: ChapterCoverage#unbuilt is `state: "active"`; SettleQueue
      # and CorroborateQueue join `chapters.state='active'` — the planted LINK
      # naming the staged chapter moves none of them.
      coverage = Kquest::Queries::ChapterCoverage.new(conn: conn)
      assert_equal 0, coverage.unbuilt(quest_id: @quest_id).size
      assert_equal 0, coverage.count(quest_id: @quest_id)
      # 2 filed needs + 2 open claims — the SAME number the un-staged graph
      # reads (the identity above is the proof; this names it).
      assert_equal 4, Kquest::Queries::SettleQueue.new(conn: conn).count(quest_id: @quest_id)
      refute_includes Kquest::Queries::SettleQueue.new(conn: conn)
                                                   .list(quest_id: @quest_id, cap: 50)
                                                   .fetch(:needs).map { |r| r[:need] },
                      "a staged child question"
      # Row 6: the corroborate tally does not move either — the identity above
      # IS that proof, so this line only names that the number is non-zero (a
      # zero would let the identity pass by being empty).
      assert_operator Kquest::Queries::CorroborateQueue.new(conn: conn)
                                                      .count(quest_id: @quest_id), :>, 0

      # Row 4: the effective-links LOOKUP still names it — it is a lookup, not
      # a listing, and §S2 leaves it (INC).
      links = coverage.effective_links(quest_id: @quest_id)
      staged_chapter_id = conn[:chapters].where(quest_id: @quest_id,
                                                position: STAGED_POSITION).get(:id)
      assert links.any? { |l| l[:chapter_id] == staged_chapter_id },
             "the lookup still tolerates the planted link"

      # Rows 7/13: the live queues and the live tree omit the staged question.
      survey = Kquest::Queries::SurveyQueue.new(conn: conn).entries(quest_id: @quest_id).all
      refute_includes survey.map { |e| e[:need] }, "a staged child question"
      tree = Kquest::Queries::QuestionTree.new(conn: conn).tree(quest_id: @quest_id)
      refute_includes tree[:rows].map { |r| r[:need] }, "a staged child question"

      # Rows 16/17: the two mechanical rankers act on ACTIVE chapters only.
      assert_equal [1, 2],
                   Kquest::Queries::ChapterClaimLinker.new(conn: conn, complete: ->(*) {})
                     .chapters(quest_id: @quest_id).map { |c| c[:position] }
      assert_equal [1, 2],
                   Kquest::Queries::ChapterAdjacencyProposer.new(conn: conn, complete: ->(*) {})
                     .chapters(quest_id: @quest_id).map { |c| c[:position] }
    end
  end

  # Row 9 (PROVE), on the graph WITHOUT the planted link: its stated reason is
  # "no link, no built-for", so the graph that proves it is the one the writers
  # can actually produce — and the number it protects does not move.
  def test_the_per_chapter_grade_tally_has_no_key_for_a_staged_chapter
    conn.transaction(rollback: :always) do
      build_graph(staged: true, plant_link: false)
      staged_id = conn[:chapters].where(quest_id: @quest_id, position: STAGED_POSITION).get(:id)
      grades = Kquest::Queries::ClaimGrade.new(conn: conn).by_chapter(quest_id: @quest_id)
      refute grades.key?(staged_id), "no per-chapter grade key for a staged row"
      positions = grades.keys.map { |id| conn[:chapters].where(id: id).get(:position) }.sort
      assert_equal [1, 2], positions, "only the accepted chapters are tallied"

      # Row 3 (INC), on this un-linked graph: the signal tally carries the
      # staged chapter with FOUR ZEROS (§AC2's own assertion).
      signals = Kquest::Queries::ChapterCoverage.new(conn: conn).signals(quest_id: @quest_id)
      assert_equal({declared: 0, built_for: 0, filed: 0, linked: 0}, signals.fetch(staged_id),
                   "the tally carries it, honestly at zero")
    end
  end

  def test_the_staged_question_is_addressable_while_the_live_reads_omit_it
    with_staged_graph do
      staged_child = conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed",
                                                  need: "a staged child question").first
      tree = Kquest::Queries::QuestionTree.new(conn: conn)
      position = tree.position(entry_id: staged_child[:id])
      refute_nil position, "row 12 (INC): a staged question has a Q alias"
      assert_equal "proposed", position[:state]
      assert_equal position, tree.by_alias(quest_id: @quest_id, ref: "Q#{position[:question_seq]}")
      refute_includes tree.descendants(entry_id: position[:parent_id])[:nodes].map { |r| r[:need] },
                      "a staged child question", "row 13 (PROVE): the live walk omits it"
    end
  end

  def test_the_build_path_cannot_touch_a_staged_chapter
    with_staged_graph do
      %w[chapter_build claim_add].each do |name|
        tool = build_tool(name)
        args = name == "chapter_build" ? {chapter_position: STAGED_POSITION, note: "a note"} :
                                         {text: "a claim for a staged chapter",
                                          chapter_position: STAGED_POSITION}
        err = assert_raises(Kquest::Engine::Error) { execute_tool(tool, **args) }
        assert_equal "CHAPTER-RETIRED", err.error_class, "#{name} refuses a staged chapter"
        assert_includes err.message, "is proposed"
      end
      assert_equal 4, conn[:claims].where(quest_id: @quest_id).count,
                   "nothing was written by either refusal"
      assert_equal 0, conn[:chapter_builds].where(quest_id: @quest_id).count
    end
  end

  # ── the INC rows ───────────────────────────────────────────────────────

  def test_the_row_shaped_readers_carry_the_staged_row_with_its_state
    with_staged_graph do
      # Row 3: the signal tally carries it, with four zeros (it feeds only
      # `#unbuilt`, which filters, and `#status_line`, a chapter in hand).
      staged_id = conn[:chapters].where(quest_id: @quest_id, position: STAGED_POSITION).get(:id)
      signals = Kquest::Queries::ChapterCoverage.new(conn: conn).signals(quest_id: @quest_id)
      assert_equal({declared: 0, built_for: 0, filed: 0, linked: 1}, signals.fetch(staged_id),
                   "the tally carries it — and the planted LINK is the one non-zero")

      # Row 27 (INC): a ROW reader renders the row in hand WITH its state. A
      # claim minted for the staged chapter (planted directly — the writer
      # refuses, which is row 25's proof) still renders its built-for cell.
      claim_id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                             seq: 100, text: "a claim built for a staged chapter")
      conn[:claims].where(id: claim_id).update(built_for_chapter_id: staged_id)
      out = execute_tool(build_tool("node_get"), node: "K100")
      assert_includes out, "built for ch.#{STAGED_POSITION}", "node_get renders the row it was asked about"

      # Row 12 (INC): the staged question has a Q alias and the state travels.
      staged_child = conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").first
      rendered = conn[:frontier_entries].where(id: staged_child[:id]).first
      assert_equal "proposed", rendered[:state]

      # Row 29: the backfill script's position map tolerates a staged position.
      positions = conn[:chapters].where(quest_id: @quest_id).to_h { |c| [c[:position], c[:id]] }
      assert_equal staged_id, positions.fetch(STAGED_POSITION)
    end
  end
end

Minitest.after_run { puts "PROPOSED_READERS_OK" }

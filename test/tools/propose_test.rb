# frozen_string_literal: true

require_relative "../support/tool_rig"

# `propose` — the agent's staging verb (I50 `proposal-unit`; AC3, BRIEF §6
# L20, note §2.1–§2.5).
#
# Three shapes (root chapter / root-level question / child), the stance
# recorded whatever the θ, the pace with its OWN clock, and the eight frozen
# refusal classes read back through `Texts.refusal` — never copied into this
# file.
#
# THE CLOCK IS THE DATABASE'S, and the fixture says so: `PipelineFixtures` mints
# the session with Ruby's `Time.now`, which inside the suite's one transaction
# is LATER than every `created_at` the database will stamp — so `created_at >=
# anchor` would be false, the count would be 0 and the pace refusal would be
# unreachable. `setup` re-stamps `sessions.started_at` from `now()`; a
# `briefing_turns` anchor is written the same way, and "the anchor moved
# forward" is `now() + interval '1 second'` because every statement in one
# transaction sees the SAME `now()` (test_isolation.rb's ruled consequence).
class ProposeTest < Minitest::Test
  include ToolRig

  def setup
    mint
    conn[:sessions].where(id: @session[:id]).update(started_at: Sequel.lit("now()"))
  end

  def propose(**args) = execute_tool(build_tool("propose"), **args)

  def propose_harnessed(**args)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                              config: Kquest::Engine.config(conn))
    Sync { harness.invoke(build_tool("propose"), audit_name: "propose", **args) }
  end

  def chapters = conn[:chapters].where(quest_id: @quest_id).order(:position).to_a
  def chapter_at(position) = conn[:chapters].where(quest_id: @quest_id, position: position).first
  def entries = conn[:frontier_entries].where(quest_id: @quest_id).to_a

  # The fixtures' own way of accepting (the readers are tested independently
  # of the doors; `dispose_edit_test.rb` owns the door).
  def accept_chapter(position)
    conn[:chapters].where(quest_id: @quest_id, position: position).update(state: "active")
  end

  def staged
    conn[:chapters].where(quest_id: @quest_id, state: "proposed").count +
      conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").count
  end

  # Accept a staged question AND stamp it EARLIER than the rows a later call
  # mints. `Q<n>` is a rank over `(opened_at, id)` and every `now()` inside one
  # test transaction is the same instant (test_isolation.rb's ruled
  # consequence), so without this the parent's alias would fall to the uuid and
  # a child could outrank its own parent.
  def accept_question!(row)
    conn[:frontier_entries].where(id: row.fetch(:id)).update(
      state: "open", opened_at: Sequel.lit("now() - interval '10 minutes'")
    )
    Kquest::Queries::QuestionTree.new(conn: conn)
                                 .position(entry_id: row.fetch(:id))[:question_seq]
  end

  # A CONSUMED briefing turn — the pace anchor's first arm. `offset` moves it
  # forward inside the same transaction (§S3.6: a new turn allows two more).
  def consumed_turn!(seq: 1, offset: "0 seconds")
    conn[:briefing_turns].insert(
      user_id: @user_id, quest_id: @quest_id, session_id: @session.fetch(:id), seq: seq,
      body: "the operator's turn #{seq}", state: "consumed",
      consumed_at: Sequel.lit("now() + interval '#{offset}'")
    )
  end

  def counts_snapshot = [chapters.size, entries.size]

  def assert_nothing_written
    before = counts_snapshot
    yield
    assert_equal before, counts_snapshot, "the refusal preceded every write"
  end

  # ── the three shapes ───────────────────────────────────────────────────

  def test_a_root_proposal_is_a_chapters_row_in_state_proposed
    out = propose(question: "which decades the survey covers", title: "The survey's window",
                  expansion: "refinement", reason: "the chapter's verdict depends on the window")
    assert_includes out, "ch.1"
    row = chapter_at(1)
    assert_equal "proposed", row[:state]
    assert_equal "The survey's window", row[:title]
    assert_equal "which decades the survey covers", row[:intent]
    assert_equal "propose", row[:source]
    assert_equal "refinement", row[:expansion_kind]
    assert_equal "model", row[:expansion_set_by]
    assert_equal "the chapter's verdict depends on the window", row[:expansion_reason]
    assert_includes out, "dispose position=1"
  end

  def test_a_root_proposal_takes_the_next_free_position
    propose(question: "first", title: "One", expansion: "aspect", reason: "a")
    propose(question: "second", title: "Two", expansion: "aspect", reason: "b")
    assert_equal [1, 2], chapters.map { |c| c[:position] }
    assert_equal %w[One Two], chapters.map { |c| c[:title] }
  end

  # THE HISTORIC HEURISTIC CANNOT COME BACK (§AC3). The deleted seeder took
  # the question's FIRST SENTENCE as the title — measured at `a64faa4`,
  # `ChapterSeed.title_for("What are D.J. Bernstein's rules for X? He states
  # four.")` returned "What are D.J. Bernstein's rules for X?" and dropped
  # "He states four." outright. `propose` writes the title it was GIVEN, whole.
  def test_the_title_is_the_string_passed_and_never_a_sentence_slice
    question = "What are D.J. Bernstein's rules for X? He states four."
    propose(question: question, title: question, expansion: "aspect", reason: "the count")
    row = chapter_at(1)
    assert_equal question, row[:title], "the whole string, not its first sentence"
    assert_equal question, row[:intent]
    assert_operator row[:title].length, :>, "What are D.J. Bernstein's rules for X?".length
  end

  def test_a_root_chapter_proposal_refuses_without_a_title
    # `title` is REQUIRED for a root: with no anchor and no title the call
    # names no shape at all, so no sentence of a question can ever become a
    # title.
    assert_refusal("propose", "shape-ambiguous",
                   slots: {got: "the call (no title, no chapter_position, no parent)",
                           shapes: "question+title for a root chapter; question+chapter_position " \
                                   "for a root-level question; question+parent for a descent"}) do
      propose(question: "a question with no title", expansion: "aspect", reason: "r")
    end
  end

  def test_a_root_level_question_is_a_frontier_row_filed_beside_an_accepted_chapter
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    out = propose(question: "is the window ten years or thirty", chapter_position: 1,
                  expansion: "aspect", reason: "chapter 1's claim hinges on the window")
    row = entries.first
    assert_equal "proposed", row[:state]
    assert_equal "is the window ten years or thirty", row[:need]
    assert_equal chapter_at(1)[:id], row[:chapter_id]
    assert_equal "model", row[:chapter_set_by]
    assert_equal "chapter 1's claim hinges on the window", row[:chapter_reason]
    assert_nil row[:parent_id]
    # The ROOT FILING carries the stance it chose (I56 §S7.1 — migration 43's
    # third arm): the triple beside the filing provenance, `set_by` the actor.
    assert_equal "aspect", row[:expansion_kind]
    assert_equal "model", row[:expansion_set_by]
    assert_equal "chapter 1's claim hinges on the window", row[:expansion_reason]
    assert_includes out, "STAGED"
    assert_includes out, "aspect by model", "the reply names the recorded stance and setter"
  end

  def test_a_child_proposal_carries_its_stance_and_is_in_no_queue
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    propose(question: "a root-level question", chapter_position: 1, expansion: "aspect",
            reason: "chapter 1 hinges")
    parent = entries.first
    parent_seq = accept_question!(parent)

    propose(question: "a narrower sub-question", parent: "Q#{parent_seq}",
            expansion: "refinement", reason: "the parent's answer changes if this is separate")

    child = conn[:frontier_entries].where(quest_id: @quest_id, parent_id: parent[:id]).first
    assert_equal "proposed", child[:state]
    assert_equal "refinement", child[:expansion_kind]
    assert_equal "model", child[:expansion_set_by]
    assert_equal "the parent's answer changes if this is separate", child[:expansion_reason]

    # IT IS IN NO QUEUE: a staged question is not owed (§G4 — the queues all
    # filter `state='open'`, so staged ≠ owed is a database fact).
    assert_equal 0, conn[:v_frontier_open].where(quest_id: @quest_id, entry_id: child[:id]).count
    assert_empty Kquest::Queries::ExploreQueue.new(conn: conn).entries(quest_id: @quest_id).all
                                .select { |e| e[:id] == child[:id] }
    assert_empty Kquest::Queries::SurveyQueue.new(conn: conn).entries(quest_id: @quest_id).all
                               .select { |e| e[:id] == child[:id] }
  end

  # ── the stance is recorded whatever the θ ──────────────────────────────

  def test_the_stance_is_recorded_at_every_theta_and_nothing_refuses_on_theta
    # The dial's THREE values, each recording the stance the proposer chose —
    # and the ∀θ ruling: `rival` at `depth` is a ROW, not a judgement.
    [["depth", "refinement"], ["balanced", "aspect"], ["breadth", "rival"]].each_with_index do |(theta, stance), i|
      conn[:quests].where(id: @quest_id).update(theta: theta)
      propose(question: "the #{theta} cut", title: "The #{theta} cut", expansion: stance,
              reason: "how this row stands to its mover", operator_asked: i.positive?)
      row = chapter_at(i + 1)
      assert_equal stance, row[:expansion_kind], "#{theta}: recorded as #{stance}"
      assert_equal "model", row[:expansion_set_by]
      assert_equal "proposed", row[:state]
    end

    # And a DESCENT under an accepted question at depth: `refinement` recorded,
    # then `rival` recorded — nothing refuses on θ.
    conn[:quests].where(id: @quest_id).update(theta: "depth")
    accept_chapter(1)
    propose(question: "a root-level question", chapter_position: 1, expansion: "aspect",
            reason: "chapter 1 hinges", operator_asked: true)
    parent = entries.first
    q = accept_question!(parent)

    propose(question: "deeper", parent: "Q#{q}", expansion: "refinement",
            reason: "strictly narrower", operator_asked: true)
    propose(question: "a rival line", parent: "Q#{q}", expansion: "rival",
            reason: "the parent's premise is contested", operator_asked: true)

    conn[:quests].where(id: @quest_id).update(theta: "breadth")
    propose(question: "beside it", chapter_position: 1, expansion: "aspect",
            reason: "another face, same granularity", operator_asked: true)

    kinds = conn[:frontier_entries].where(quest_id: @quest_id).select_map(:expansion_kind)
    assert_includes kinds, "refinement"
    assert_equal "rival", conn[:frontier_entries]
      .where(quest_id: @quest_id, need: "a rival line").first[:expansion_kind]
  end

  def test_the_write_path_reads_no_theta_at_all
    # Nothing in `propose` reads the dial: the ONLY θ reader this iteration
    # adds is the briefing's `STANCE:` line, from the one band table. So
    # `rival` at `depth` is a row, not a judgement.
    source = File.read(File.expand_path("../../lib/kquest/tools/propose.rb", __dir__))
    %w[THETAS BAND Theta].each do |token|
      refute_includes source, token, "propose reads no dial (#{token})"
    end
  end

  # ── topic ──────────────────────────────────────────────────────────────

  def test_topic_freezes_the_quest_in_the_same_write
    propose(question: "which decades", title: "The window", expansion: "aspect", reason: "r",
            topic: "what determines long-horizon returns")
    assert_equal "what determines long-horizon returns",
                 conn[:quests].where(id: @quest_id).first[:topic]
    assert_equal 1, chapters.size
  end

  # ── the pace, with its own clock ───────────────────────────────────────

  # BACKLOG §G V3 (1) — I59 `rivals` (operator ruling, arc 3 ENTRY 3): each
  # rival its own proposal against the pace, the pace widens 1–2 → 1–3. Three
  # land; the FOURTH is refused with count: 3, writing nothing.
  def test_three_proposals_land_and_the_fourth_refuses_writing_nothing
    propose(question: "one", title: "One", expansion: "aspect", reason: "a")
    propose(question: "two", title: "Two", expansion: "aspect", reason: "b")
    propose(question: "three", title: "Three", expansion: "aspect", reason: "c")
    assert_equal 3, staged
    assert_nothing_written do
      assert_refusal("propose", "proposal-pace",
                     slots: {count: 3, anchor: build_tool("propose").turn_anchor.utc.iso8601}) do
        propose(question: "four", title: "Four", expansion: "aspect", reason: "d")
      end
    end
    assert_equal 3, staged
  end

  # BACKLOG §G V3 (1) — I59 `rivals`: a new consumed turn moves the anchor and
  # allows THREE more (the pace is per turn, never a total).
  def test_a_new_consumed_turn_moves_the_anchor_and_allows_three_more
    propose(question: "one", title: "One", expansion: "aspect", reason: "a")
    propose(question: "two", title: "Two", expansion: "aspect", reason: "b")
    propose(question: "three", title: "Three", expansion: "aspect", reason: "c")
    consumed_turn!(seq: 1, offset: "1 second")
    propose(question: "four", title: "Four", expansion: "aspect", reason: "d")
    propose(question: "five", title: "Five", expansion: "aspect", reason: "e")
    propose(question: "six", title: "Six", expansion: "aspect", reason: "f")
    assert_equal 6, staged
  end

  def test_operator_asked_escapes_the_pace_and_the_argument_is_audited_verbatim
    propose(question: "one", title: "One", expansion: "aspect", reason: "a")
    propose(question: "two", title: "Two", expansion: "aspect", reason: "b")
    propose_harnessed(question: "three", title: "Three", expansion: "aspect", reason: "c",
                      operator_asked: true)
    row = chapter_at(3)
    assert_equal "proposed", row[:state]
    assert_equal "propose:operator-asked", row[:source], "the ROW says the operator asked"

    call = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "propose")
                            .order(:seq).last
    refute_nil call
    assert_equal true, call[:ok]
    args = call[:args].is_a?(String) ? JSON.parse(call[:args]) : call[:args]
    assert_equal true, args["operator_asked"], "the ask is recorded verbatim (L13)"
  end

  def test_the_total_never_refuses
    # Twenty staged rows, all minted BEFORE this turn: the pace counts the
    # turn, never the total — the operator's disposal is the count.
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    20.times do |i|
      conn[:frontier_entries].insert(
        user_id: @user_id, quest_id: @quest_id, need: "an older staged question #{i}",
        uncertainty: 3, relevance: 3, state: "proposed", spawned_by_phase_id: @session[:phase_id],
        created_at: Sequel.lit("now() - interval '1 hour'")
      )
    end
    assert_equal 20, conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").count
    propose(question: "the twenty-first call", chapter_position: 1, expansion: "aspect",
            reason: "it is legal: the turn's pace holds")
    assert_equal 21, conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").count
  end

  def test_with_no_consumed_turn_the_session_start_is_the_anchor
    propose(question: "one", title: "One", expansion: "aspect", reason: "a")
    tool = build_tool("propose")
    started = conn[:sessions].where(id: @session.fetch(:id)).get(:started_at)
    assert_equal started, tool.turn_anchor, "the fallback anchor is the session's own row"
    assert_equal 1, tool.staged_this_turn
  end

  # ── the eight refusals, read back through Texts ────────────────────────

  def test_text_blank
    assert_refusal("propose", "text-blank", slots: {field: "question="}) do
      propose(question: "   ", title: "A title", expansion: "aspect", reason: "r")
    end
    assert_refusal("propose", "text-blank", slots: {field: "topic="}) do
      propose(question: "a question", title: "A title", expansion: "aspect", reason: "r",
              topic: "  ")
    end
    assert_equal [], chapters
  end

  # I59 §S1.3 (the failed-tool-calls ruling §3.8): `title` + `chapter_position`
  # is no longer ambiguous — the arm LANDS AT the position by the pen's own
  # move law (the reply states the placement); the `title + parent` arm is
  # STILL ambiguous, the class and its teaching byte-unchanged.
  def test_shape_ambiguous_refuses_a_title_on_a_question_shape
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    out = propose(question: "the placed chapter", title: "Placed", expansion: "aspect",
                  reason: "the operator named the place", chapter_position: 1)
    assert_equal "Placed", chapter_at(1).fetch(:title), "the at-position arm lands AT 1"
    assert_equal [1, 2], chapters.map { |c| c[:position] }
    assert_equal ["Placed", "Root"], chapters.map { |c| c[:title] }
    assert_includes out, "placed at position 1 of 2"
    assert_refusal("propose", "shape-ambiguous",
                   slots: {got: "title + parent",
                           shapes: "question+title for a root chapter; question+chapter_position " \
                                   "for a root-level question; question+parent for a descent"}) do
      propose(question: "q", title: "A title", parent: "Q1", expansion: "aspect", reason: "r")
    end
  end

  def test_stance_required_and_stance_unknown
    call = Kquest::Tools::Texts.canonical_calls("propose").first
    assert_refusal("propose", "stance-required", slots: {call: call}) do
      propose(question: "q", title: "A title", reason: "a why with no stance")
    end
    assert_refusal("propose", "stance-required", slots: {call: call}) do
      propose(question: "q", title: "A title", expansion: "aspect")
    end
    assert_refusal("propose", "stance-unknown",
                   slots: {got: "tangent", takes: "aspect | refinement | rival"}) do
      propose(question: "q", title: "A title", expansion: "tangent", reason: "r")
    end
    assert_equal [], chapters
  end

  def test_unknown_chapter
    assert_refusal("propose", "unknown-chapter", slots: {chapter: "9"}) do
      propose(question: "q", chapter_position: 9, expansion: "aspect", reason: "r")
    end
  end

  def test_chapter_not_accepted_in_all_three_states
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    # proposed
    assert_refusal("propose", "chapter-not-accepted",
                   slots: {position: 1, title: "Root", state: "proposed"}) do
      propose(question: "q", chapter_position: 1, expansion: "aspect", reason: "r")
    end
    # retired
    conn[:chapters].where(quest_id: @quest_id, position: 1).update(state: "retired")
    assert_refusal("propose", "chapter-not-accepted",
                   slots: {position: 1, title: "Root", state: "retired"}) do
      propose(question: "q", chapter_position: 1, expansion: "aspect", reason: "r")
    end
    # further_work
    conn[:chapters].where(quest_id: @quest_id, position: 1).update(state: "further_work")
    assert_nothing_written do
      assert_refusal("propose", "chapter-not-accepted",
                     slots: {position: 1, title: "Root", state: "further_work"}) do
        propose(question: "q", chapter_position: 1, expansion: "aspect", reason: "r")
      end
    end
    assert_equal 0, entries.size
  end

  def test_unknown_question
    assert_refusal("propose", "unknown-question",
                   slots: {id: "Q99"}) do
      propose(question: "q", parent: "Q99", expansion: "aspect", reason: "r")
    end
    assert_refusal("propose", "unknown-question",
                   slots: {id: "(no question in the call — pass the question alias at the top " \
                               "level, e.g. question:\"Q<n>\", never nested under fields:)"}) do
      propose(question: "q", parent: "  ", expansion: "aspect", reason: "r")
    end
  end

  # L23 as amended (I59 `rivals`): a question and its rival are proposed
  # TOGETHER — a descent may name a parent STAGED in this same turn
  # (state=proposed); a CLOSED parent still refuses, with the re-worded text.
  def test_a_staged_parent_carries_a_child_and_a_closed_parent_refuses
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    propose(question: "a root-level question", chapter_position: 1, expansion: "aspect",
            reason: "chapter 1 hinges")
    parent = entries.first
    q = Kquest::Queries::QuestionTree.new(conn: conn).position(entry_id: parent[:id])[:question_seq]

    # STAGED parent — the child LANDS under it
    propose(question: "a child of a staged row", parent: "Q#{q}", expansion: "rival",
            reason: "the rival reading")
    child = entries.find { |e| e[:parent_id] }
    refute_nil child, "a staged parent carries a descent"
    assert_equal "proposed", child[:state]
    assert_equal parent[:id], child[:parent_id]
    assert_equal "rival", child[:expansion_kind]

    # CLOSED parent
    conn[:frontier_entries].where(id: parent[:id]).update(
      state: "closed", closed_at: Sequel.lit("now()"), closure_type: "fetch"
    )
    assert_refusal("propose", "parent-not-open",
                   slots: {alias: "Q#{q}", state: "closed"}) do
      propose(question: "a child of a closed row", parent: "Q#{q}", expansion: "aspect", reason: "r")
    end
    assert_equal 2, entries.size
  end
  # ── I51 `briefing-pen`: the actor ─────────────────────────────────────

  # The row records WHO staged it: `expansion_set_by` and `chapters.source` both
  # name the actor, and the OPERATOR's own hand is never paced (their hand is not
  # the agent's turn) — with the escape recorded like every other argument.
  def test_actor_operator_lands_the_row_with_operator_provenance_and_is_never_paced
    propose(question: "first", title: "one", expansion: "aspect", reason: "r")
    propose(question: "second", title: "two", expansion: "aspect", reason: "r")
    # The pace is now reached for the agent (2 staged this turn).
    assert_equal 2, staged

    row_id = propose(question: "the operator's own", title: "three", expansion: "refinement",
                     reason: "the operator asked for it", actor: "operator")
    _ = row_id
    third = chapter_at(3)
    assert_equal "operator", third.fetch(:expansion_set_by)
    assert_equal "propose:operator", third.fetch(:source),
                 "the source names the ACTOR, not merely the ask"
    assert_equal "refinement", third.fetch(:expansion_kind)
    assert_equal 3, staged, "the operator's own proposal is not paced"
  end

  def test_actor_model_is_the_landed_default_byte_for_byte
    propose(question: "the agent's", title: "one", expansion: "aspect", reason: "r")

    row = chapter_at(1)
    assert_equal "model", row.fetch(:expansion_set_by)
    assert_equal "propose", row.fetch(:source)

    propose(question: "asked", title: "two", expansion: "aspect", reason: "r",
            actor: "model", operator_asked: true)
    assert_equal "propose:operator-asked", chapter_at(2).fetch(:source),
                 "an explicit actor=model with the ask keeps the landed source"
  end

  def test_actor_operator_lands_the_question_shapes_with_operator_provenance
    propose(question: "chapter", title: "one", expansion: "aspect", reason: "r")
    accept_chapter(1)

    propose(question: "filed by the operator", chapter_position: 1, expansion: "aspect",
            reason: "r", actor: "operator")
    filed = entries.first
    assert_equal "operator", filed.fetch(:chapter_set_by),
                 "the FILING says who filed it (the root-level shape's provenance)"

    accept_question!(filed) # a descent hangs under an OPEN question
    propose(question: "a descent", parent: "Q1", expansion: "aspect", reason: "r",
            actor: "operator")
    child = entries.find { |e| e[:parent_id] }
    assert_equal "operator", child.fetch(:expansion_set_by)
  end

  def test_actor_unknown_is_refused_rather_than_guessed
    assert_refusal("propose", "actor-unknown",
                   slots: {got: "banana", takes: "model | operator"}) do
      propose(question: "q", title: "t", expansion: "aspect", reason: "r", actor: "banana")
    end
    assert_empty chapters, "a refused actor wrote nothing"
  end

  # BACKLOG §G V3 (1) — I59 `rivals`: the agent's FOURTH is refused at count 3
  # and the operator's hand is not paced.
  def test_the_operator_actor_escapes_the_pace_and_the_agent_does_not
    propose(question: "one", title: "one", expansion: "aspect", reason: "r")
    propose(question: "two", title: "two", expansion: "aspect", reason: "r")
    propose(question: "three", title: "three", expansion: "aspect", reason: "r")
    # The agent's FOURTH is refused…
    assert_refusal("propose", "proposal-pace",
                   slots: {count: 3, anchor: conn[:sessions].where(id: @session[:id])
                                                    .get(:started_at).utc.iso8601}) do
      propose(question: "four", title: "four", expansion: "aspect", reason: "r")
    end
    # …and the operator's is not.
    propose(question: "four", title: "four", expansion: "aspect", reason: "r",
            actor: "operator")
    assert_equal 4, staged
  end

end

Minitest.after_run { puts "PROPOSE_OK" }

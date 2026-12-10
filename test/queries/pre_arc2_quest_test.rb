# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/proposal_fixtures"

# A PRE-ARC-2 QUEST (I50 `proposal-unit`; AC8, note §2.3, Grounds G8).
#
# `be41a10c-3f72-49c8-853e-e80b180e0f83` is `state = complete`, six chapters,
# ALL `state='active'`, `theta` NULL, `intent` non-null, `source =
# 'topic_questions[i]'` — the old path's fingerprint, measured read-only in the
# dev database. This file builds that shape and proves the three things the AC
# asks, in the ORDER it asks them:
#
#   1. NOTHING IS BACK-FILLED AND NOTHING IS INVENTED. The migration writes no
#      stance and no state; a sixth-chapter old-path quest reads all-null stance
#      and `active`, and `ck_chapters_expansion_provenance` accepts it (the
#      all-null arm).
#   2. IT IS NOT A SECOND CLASS OF ROW. Every §S2 reader treats it exactly as it
#      treats any accepted chapter — the `ContractedOutline` payload of the old
#      quest EQUALS the payload of the same six chapters built through
#      `propose` + `dispose`.
#   3. IT CAN BE PROPOSED ONTO AND DISPOSED OF, and no door in this lane changes
#      its lifecycle. There is no Finalize here (note §2.6 is ENTRY 2's), so a
#      quest mid-briefing stays mid-briefing: the census's `11 / 69 / 19`
#      readings are unchanged, and this test says so rather than implying it.
class PreArc2QuestTest < Minitest::Test
  include ToolRig

  QUESTIONS = [
    "What are D.J. Bernstein's rules for X? He states four.",
    "Which proof structure does the standard actually require?",
    "How is the key kept secret across the rotation?",
    "What does the 1993 follow-up revise, if anything?",
    "Which fields study text-as-evidence, and how?",
    "When does the distinction collapse?"
  ].freeze
  TITLES = QUESTIONS.map { |q| "chapter: #{q[0, 40]}" }.freeze

  def setup
    mint
    conn[:sessions].where(id: @session[:id]).update(started_at: Sequel.lit("now()"))
    @operator = ProposalFixtures.operator_session(conn, {user_id: @user_id, quest_id: @quest_id,
                                                         phase_id: @session.fetch(:phase_id)})
    @round = 10
  end

  def next_round = @round += 1

  def agent_tool(name) = build_tool(name)

  def operator_tool(name)
    Kquest::Tools.build(name, conn: conn, session: @operator, ledger: nil, config: default_config)
  end

  # The measured dev-row shape, six chapters.
  def old_path_quest(quest_id: @quest_id, user_id: @user_id)
    QUESTIONS.each_with_index do |q, i|
      conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: i + 1,
                             title: TITLES[i], intent: q, state: "active",
                             source: "topic_questions[#{i}]")
    end
  end

  def uuid = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/

  def scrub(value, seen = {})
    case value
    when Hash then value.to_h { |k, v| [scrub(k, seen), scrub(v, seen)] }
    when Array then value.map { |v| scrub(v, seen) }
    when String
      return value unless uuid.match?(value)

      seen[value] ||= "U#{seen.size + 1}"
    else value
    end
  end

  # ── 1. nothing is back-filled ──────────────────────────────────────────

  def test_the_old_path_rows_are_legal_with_a_null_stance_and_still_active
    old_path_quest
    rows = conn[:chapters].where(quest_id: @quest_id).order(:position).to_a
    assert_equal 6, rows.size
    rows.each do |r|
      assert_equal "active", r[:state]
      assert_nil r[:expansion_kind], "no stance was invented (§2.3's null arm)"
      assert_nil r[:expansion_set_by]
      assert_nil r[:expansion_reason]
      assert_nil r[:theta], "and no θ was invented"
      assert_match(/\Atopic_questions\[\d\]\z/, r[:source])
      refute_nil r[:intent]
    end
    # The θ resolution reads the QUEST's dial with `inherited: true`.
    thetas = Kquest::Queries::Theta.new(conn: conn).chapters(quest_id: @quest_id)
    assert_equal [true] * 6, thetas.map { |t| t[:inherited] }
  end

  # ── 2. it is not a second class of row ────────────────────────────────

  def test_the_old_quests_outline_equals_the_proposed_and_accepted_quests
    old_path_quest
    old_outline = scrub(Kquest::Queries::ContractedOutline.new(conn: conn)
                            .call(quest_id: @quest_id))

    # The SAME six chapters, built through the doors: propose (the agent's
    # session) then dispose accept (the operator's).
    conn.transaction(rollback: :always) do
      conn[:chapters].where(quest_id: @quest_id).delete
      QUESTIONS.each_with_index do |q, i|
        execute_tool(agent_tool("propose"), question: q, title: TITLES[i],
                                            expansion: "aspect", reason: "the briefing's cut",
                                            operator_asked: true)
        execute_tool(operator_tool("dispose"), position: i + 1, disposition: "accept")
      end
      built = scrub(Kquest::Queries::ContractedOutline.new(conn: conn)
                        .call(quest_id: @quest_id))
      assert_equal old_outline, built,
                   "an old-path quest is NOT a second class of row: the outline payloads are equal"
      assert_equal 6, built.fetch(:totals).fetch(:sections)
    end
  end

  def test_every_reader_treats_the_old_path_chapters_as_accepted
    old_path_quest
    map = Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id)
    assert_equal (1..6).to_a, map[:chapters].map { |c| c[:position] }
    sample = Kquest::Queries::SurpriseSample.new(conn: conn).sample(quest_id: @quest_id)
    assert_equal (1..6).to_a, sample.map { |c| c[:position] }
    counts = Kquest::Queries::QuestionTree.new(conn: conn).counts(quest_id: @quest_id)
    assert_equal (1..6).to_a, counts[:chapters].map { |c| c[:position] }

    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                                    round_no: next_round, state: "pending")
    contract = Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: phase_id).first,
      session: {id: @session.fetch(:id), user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: {}, model_config: {}, stop_rules: []}
    )
    text = contract.send(:topic_text)
    assert_equal QUESTIONS, text.lines.grep(/\A\d+\. /).map { |l| l.chomp.sub(/\A\d+\. /, "") },
                 "the prompt names all six, from the rows' own intents"
    assert_equal 6, contract.send(:chapter_lines).grep(/\ACHAPTER \d+ —/).size

    briefing_phase = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id,
                                          kind: "decompose", round_no: next_round, state: "pending")
    boundary = Kquest::Orchestrator::BriefingContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: briefing_phase).first,
      session: {id: @session.fetch(:id), user_id: @user_id, quest_id: @quest_id,
                phase_id: briefing_phase, model: "test-model"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: {}, model_config: {}, stop_rules: []},
      ledger: Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    ).send(:boundary_state)
    assert_includes boundary, QUESTIONS.first
  end

  # ── 3. proposable onto, disposable, and nothing finalizes it ───────────

  def test_it_is_proposable_onto_at_position_seven
    old_path_quest
    execute_tool(agent_tool("propose"), question: "a seventh question", title: "a seventh chapter",
                                        expansion: "aspect", reason: "the next cut")
    rows = conn[:chapters].where(quest_id: @quest_id).order(:position).to_a
    assert_equal (1..7).to_a, rows.map { |c| c[:position] }
    assert_equal %w[active] * 6 + %w[proposed], rows.map { |c| c[:state] }
    assert_equal "a seventh question", rows.last[:intent]
  end

  def test_it_is_editable_and_a_staged_row_beside_it_is_accepted
    old_path_quest
    execute_tool(operator_tool("edit"), position: 1, theta: "depth",
                                       reason: "this chapter is load-bearing here")
    row = conn[:chapters].where(quest_id: @quest_id, position: 1).first
    assert_equal "depth", row[:theta]
    assert_equal "operator", row[:theta_set_by]
    assert_equal "active", row[:state], "the pen does not touch the lifecycle"

    execute_tool(agent_tool("propose"), question: "a staged question", chapter_position: 2,
                                        expansion: "aspect", reason: "chapter 2 hinges")
    execute_tool(operator_tool("dispose"), question: "Q1", disposition: "accept")
    assert_equal "open", conn[:frontier_entries].where(quest_id: @quest_id).get(:state),
                 "and a staged row beside it is disposable exactly as anywhere else"
  end

  # THE RULING, SAID OUT LOUD (note §2.6 is ENTRY 2's): no door in this lane
  # finalizes anything. The quest row's state is untouched by all three verbs,
  # and there is no new phase kind, transition row or stop rule.
  def test_no_door_in_this_lane_changes_the_quests_lifecycle
    old_path_quest
    before = conn[:quests].where(id: @quest_id).first
    execute_tool(agent_tool("propose"), question: "q", title: "t", expansion: "aspect", reason: "r")
    execute_tool(operator_tool("dispose"), position: 7, disposition: "accept")
    execute_tool(operator_tool("edit"), position: 1, intent: "a sharper intent")
    after = conn[:quests].where(id: @quest_id).first
    assert_equal before[:state], after[:state]
    assert_equal before[:stop], after[:stop]
    assert_equal before[:theta], after[:theta]

    root = File.expand_path("../..", __dir__)
    kinds = File.read(File.join(root, "config/db/structure.sql"))
                .lines.grep(/CONSTRAINT ck_phases_kind CHECK/).first
                .scan(/'[a-z-]+'::text/).size
    transitions = File.readlines(File.join(root, "config/db/seeds/transitions.tsv"))
                      .each_with_index.count { |l, i| i.positive? && !l.strip.empty? }
    stops = File.readlines(File.join(root, "config/db/seeds/stop-rules.tsv"))
                .each_with_index.count { |l, i| i.positive? && !l.strip.empty? }
    # I56 `stop-dial-conformance` moved the transition rows 69 → 77 (each
    # band's drained row became three); I57 `build-yields-to-owed` moved them
    # 77 → 88 (four build-returns, three θ-free owed rows, the churn
    # map-promote, the three termini); the kinds and stop rules do not move.
    # I64 section-review re-aim: 88 → 95 — the seven accept-loop rows join;
    # no new phase kind and no stop rule moves. I65 ladder-assembly §G6
    # re-aim: 95 → 102 — the seven ladder rows join; kinds and stops hold.
    # I66 continuous-acceptance §G6 re-aim: 102 → 108 — the seven
    # section-loop rows join and I57's θ-free explore hand-off leaves
    # (R0/R2/R7/R9); the kinds and stops hold (the exit-label CHECK is
    # widened 44 → 45, not the phase-kind CHECK).
    assert_equal [11, 108, 19], [kinds, transitions, stops],
                 "no new phase kind or stop rule; the transition census reads 108 (§AC9's census)"
  end
end

Minitest.after_run { puts "PRE_ARC2_OK" }

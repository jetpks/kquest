# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/queries/briefing_state"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/launcher"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE BRIEFING'S DERIVED STATE — ONE reader (I51 `briefing-pen`; AC5, Spec
# §S1.4). The terminus is Finalize, and the fact it writes lives on the briefing
# session's own row (`sessions.finalized_at`): `quests.state` is never written
# and `ck_quests_state` keeps its five values. This file proves the payload (the
# terminus, the two counts, the budget lines, the four refusals and the frozen
# labels) AND the property the whole derivation exists for: flipping ONE column
# moves BOTH consumers — `PhaseRunner`'s `:awaiting_briefing` gate and
# `Launcher`'s selection — in one test, without touching `quests.state`.
class BriefingStateTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(
      conn, topic: "The briefing's terminus", web_call_budget: 40, token_budget: 900_000,
             spend_budget_usd: 2.5
    )
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def state = @state ||= Kquest::Queries::BriefingState.new(conn: conn)

  def quest_row = conn[:quests].where(id: @quest_id).first

  def mint_phase(kind: "decompose", round_no: 1, state: "pending", started_at: nil)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: round_no,
                         state: state, started_at: started_at)
  end

  def mint_session(purpose: "briefing")
    phase_id = conn[:phases].where(quest_id: @quest_id).get(:id) || mint_phase
    conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: phase_id,
                           mode: "interactive", driver: "operator", model: "briefing-test",
                           purpose: purpose)
  end

  def mint_chapter(position:, state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: "chapter #{position}", state: state)
  end

  # The briefing's ACCEPTANCE, written the way the door writes it: ended first,
  # then stamped (ck_sessions_finalized refuses the other order). `ago:` moves
  # the whole stamp into the past, which is how a SECOND briefing's acceptance
  # is provably newer (`now()` is the TRANSACTION's clock, so two stamps in one
  # transaction are equal by construction — the door's own finalizes are not).
  def finalize!(session_id, ago: nil)
    if ago
      conn[:sessions].where(id: session_id)
                     .update(started_at: Sequel.lit("now() - interval '#{ago + 1} hours'"))
    end
    ended = ago ? Sequel.lit("now() - interval '#{ago} hours'") : Sequel.lit("now()")
    conn[:sessions].where(id: session_id).update(ended_at: ended)
    conn[:sessions].where(id: session_id).update(finalized_at: ended)
  end

  def sign_off!(session_id)
    conn[:sessions].where(id: session_id).update(ended_at: Sequel.lit("now()"))
  end

  # ── the payload ────────────────────────────────────────────────────────

  def test_a_fresh_quest_awaits_its_briefing_and_cannot_finalize
    payload = state.terminus(quest_id: @quest_id)

    assert_equal false, payload.fetch(:finalized)
    assert_nil payload.fetch(:finalized_at)
    assert_nil payload.fetch(:finalized_session_id)
    assert_nil payload.fetch(:open_session), "no session is open day one"
    assert_equal false, payload.fetch(:build_begun), "no phase has started"
    assert_equal true, payload.fetch(:awaiting), "in briefing: no build, nothing accepted"
    assert_nil payload.fetch(:staged), "no outline was passed — no count is invented"
    assert_nil payload.fetch(:accepted)
    assert_equal({web_calls: 40, tokens: 900_000, spend_usd: 2.5}, payload.fetch(:budget),
                 "the THREE budget lines are the quest's own columns (D8: the machine's numbers)")
    assert_equal false, payload.fetch(:can_finalize)
    assert_equal format(Kquest::Queries::BriefingState::NO_SESSION, @quest_id),
                 payload.fetch(:finalize_refusal),
                 "the page renders the door's own words — it does not guess (AGENTS.md)"
    assert_equal Kquest::Queries::BriefingState::LABELS, payload.fetch(:label)
  end

  def test_the_two_counts_come_from_the_passed_outline
    mint_chapter(position: 1)
    mint_chapter(position: 2)
    mint_chapter(position: 3, state: "proposed")

    without = state.terminus(quest_id: @quest_id)
    assert_nil without.fetch(:staged)
    assert_nil without.fetch(:accepted)

    outline = {staged: [{position: 3, title: "staged"}], sections: [], totals: {}}
    with = state.terminus(quest_id: @quest_id, outline: outline)
    assert_equal 1, with.fetch(:staged), "staged is the reader's own staged rows"
    assert_equal 2, with.fetch(:accepted),
                 "accepted is the COUNT of accepted chapters — a capped section list would " \
                 "undercount a sixty-chapter skeleton (AC7)"
    assert_equal 2, state.accepted_count(quest_id: @quest_id),
                 "and it is the SAME read the Finalize zero guard takes"
  end

  def test_the_frozen_labels_say_what_the_numbers_mean
    labels = Kquest::Queries::BriefingState::LABELS
    assert_includes labels.fetch(:terminus), "ACCEPTED when you Finalize"
    assert_includes labels.fetch(:terminus), "leaves the quest in briefing"
    assert_includes labels.fetch(:signal), "STAGED row is not scope"
    assert_includes labels.fetch(:signal), "nothing here refuses on a count",
                    "the count is a SIGNAL, never a refusal (note §2.2, BRIEF §6 L15)"
    assert_includes labels.fetch(:signal), "budget",
                    "and the budget is what bounds the build — not a per-build estimate"
  end

  # ── the four refusals, in the door's own order ─────────────────────────

  def test_the_refusal_walks_the_four_preconditions
    # 1. no open session
    assert_equal format(Kquest::Queries::BriefingState::NO_SESSION, @quest_id),
                 state.finalize_refusal(quest_id: @quest_id)

    # 2. an open session that is not a briefing
    repair = mint_session(purpose: "repair")
    mint_chapter(position: 1)
    assert_equal format(Kquest::Queries::BriefingState::NOT_A_BRIEFING, "repair"),
                 state.finalize_refusal(quest_id: @quest_id)
    conn[:sessions].where(id: repair).update(ended_at: Sequel.lit("now()"))

    # 3. a complete/archived quest
    briefing = mint_session(purpose: "briefing")
    conn[:quests].where(id: @quest_id).update(state: "complete")
    assert_equal format(Kquest::Queries::BriefingState::TERMINAL_QUEST, "\"complete\""),
                 state.finalize_refusal(quest_id: @quest_id)

    # 4. an empty accepted set (the ZERO guard, never a cap)
    conn[:quests].where(id: @quest_id).update(state: "active")
    conn[:chapters].where(quest_id: @quest_id).update(state: "proposed")
    assert_equal Kquest::Queries::BriefingState::EMPTY_SCOPE,
                 state.finalize_refusal(quest_id: @quest_id)

    # and with one accepted chapter the door opens
    conn[:chapters].where(quest_id: @quest_id, position: 1).update(state: "active")
    assert_nil state.finalize_refusal(quest_id: @quest_id)
    payload = state.terminus(quest_id: @quest_id)
    assert_equal true, payload.fetch(:can_finalize)
    assert_nil payload.fetch(:finalize_refusal)
    assert_equal({id: briefing, purpose: "briefing",
                  started_at: payload.fetch(:open_session).fetch(:started_at)},
                 payload.fetch(:open_session),
                 "the page can say WHICH contract is live")
  end

  # ── the ONE derivation, and the two consumers that read it ─────────────

  def test_ck_quests_state_is_the_catalog_five_and_no_briefing
    defn = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                      "WHERE conname = 'ck_quests_state'").first[:def]
    assert_equal 5, defn.scan(/'([a-z]+)'::text/).flatten.size
    refute_includes defn, "'briefing'"
  end

  def test_flipping_one_column_moves_both_consumers_and_writes_no_quest_state
    phase_id = mint_phase(kind: "decompose", round_no: 1, state: "pending")
    # The AC4.3 shape: the operator SIGNED OFF without finalizing, so no session
    # is open and the quest is still in briefing. The flip below is the one
    # column (`finalized_at`), never a quests write — and the fixture holds no
    # open session, so the launcher's conversation conjunct cannot mask the flip.
    session_id = mint_session(purpose: "briefing")
    sign_off!(session_id)
    runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn)
    )
    # `quests_with_work` is the launcher's SELECTION seam — the private read the
    # public `tick` composes (calling it directly keeps this test off the redis
    # worker registry, which the selection never consults).
    launcher = Kquest::Orchestrator::Launcher.new(conn: conn, registry: nil)
    selected = -> { launcher.send(:quests_with_work).map { |q| q.fetch(:id) } }
    phase_row = conn[:phases].where(id: phase_id).first

    assert_equal :awaiting_briefing, runner.run_next(@quest_id),
                 "the runner's gate: the build may not start before Finalize"
    refute_includes selected.call, @quest_id,
                    "and the launcher does not summon a worker for it"

    conn[:sessions].where(id: session_id).update(finalized_at: Sequel.lit("now()"))

    refute runner.send(:awaiting_briefing?, phase_row, quest_row),
           "the same runner gate, flipped by ONE column"
    assert_includes selected.call, @quest_id,
                    "and the launcher selects the quest — the two consumers cannot disagree"
    assert_equal "active", quest_row.fetch(:state),
                 "quests.state was never written: the terminus is a SESSION fact"
    assert_equal session_id, state.terminus(quest_id: @quest_id).fetch(:finalized_session_id)
  end

  def test_build_begun_is_a_phases_fact_whatever_the_agenda_says
    mint_phase(kind: "settle", round_no: 1, state: "running", started_at: Time.now)

    assert_equal true, state.build_begun?(quest_id: @quest_id)
    assert_equal false, state.awaiting?(quest_id: @quest_id),
                 "a quest that has begun building is never awaiting a briefing"
    assert_equal false, state.finalized?(quest_id: @quest_id),
                 "and 'not awaiting' is not 'finalized' — the two facts are independent"
  end

  def test_briefings_are_plural_and_the_second_one_accepts_the_skeleton_as_it_stands
    first = mint_session(purpose: "briefing")
    finalize!(first, ago: 1)
    mint_chapter(position: 1, state: "proposed")

    second = mint_session(purpose: "briefing")
    assert_equal 2, conn[:sessions].where(quest_id: @quest_id, purpose: "briefing").count,
                 "two briefing sessions are legal — no code path counts them"

    mint_chapter(position: 2)
    finalize!(second)

    payload = state.terminus(quest_id: @quest_id)
    assert_equal second, payload.fetch(:finalized_session_id),
                 "the newest acceptance is the one the page names"
    assert_equal 1, state.accepted_count(quest_id: @quest_id) - 0,
                 "a chapter accepted between the two sessions is in the accepted set"
    assert_equal true, payload.fetch(:finalized)
  end
end

Minitest.after_run { puts "BRIEFING_STATE_OK" }

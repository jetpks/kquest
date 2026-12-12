# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# The I30 `remediate` schema proofs (I01 DR-32): the LIVE database carries the
# eleventh kind (`remediate`). The two transition legs and their labels are
# RETIRED as schema by I68 `router-cutover` — the legs are
# `Kquest::Routing::RULES`, the vocabularies `Kquest::Routing::Vocabulary` —
# code, proven in this file's legs test. The explore_survey_schema_test
# chassis: OrchestratorFixtures tenancy, direct inserts, NO ToolRig.
class RemediateSchemaTest < Minitest::Test
  MIGRATION = "20261205140000_add_remediate_phase_kind.rb"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def phase(kind)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: 1)
  end

  # ── the phase kind and the transition legs ───────────────────────────

  def test_the_kind_is_admitted_and_the_catalog_has_eleven_kinds
    refute_nil phase("remediate")
    # I68 `router-cutover`: the CHECK is dropped — the kind vocabulary is CODE
    # (`Kquest::Routing::Vocabulary::PHASE_KINDS`): `remediate` is admitted,
    # `mining` still is not, eleven kinds in the landed order.
    assert_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, "remediate")
    refute_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, "mining")
    assert_equal(
      %w[decompose frontier-build descent synthesis verification descent-drain settle corroborate
         explore survey remediate], Kquest::Routing::Vocabulary::PHASE_KINDS,
      "remediate last — the I21 shape"
    )
  end

  # The retired transition CHECK's remediate legs survive as RULES (I68: the
  # routing law is code) — the six `remediated-return` rows (one per resumable
  # kind, each guard `resumes_kind = <kind>`) and the `graph_invalid` route
  # row; every leg's vocabularies are the code lists.
  def test_the_remediate_legs_survive_as_rules_inside_the_vocabulary
    returns = Kquest::Routing::RULES.select { |r| r.from == "remediate" && r.exit == "remediated-return" }
    assert_equal(6, returns.size, "one remediated-return row per resumable kind")
    assert_equal(
      %w[decompose descent descent-drain frontier-build synthesis verification],
      returns.map { |r| r.guard.delete_prefix("resumes_kind = ") }.sort,
      "each return row's guard names the kind it resumes"
    )
    assert_equal([94, 95, 96, 97, 98, 99], returns.map(&:ordinal).sort,
                 "the return rows sit in the landed ordinal order")
    returns.each do |rule|
      assert_equal(rule.to, rule.guard.delete_prefix("resumes_kind = "),
                   "rule #{rule.ordinal} resumes the kind it routes to")
      assert_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, rule.to)
    end
    route = Kquest::Routing::RULES.find { |r| r.from == "any-phase" && r.event == "graph_invalid" && r.to == "remediate" }
    refute_nil(route, "the graph_invalid route row survives")
    assert_equal("v_remediate_streak < quest.remediate_max_rounds", route.guard)
    assert_equal("graph-remediate", route.exit)
    assert_equal(100, route.ordinal, "the route row leads the wildcard block")
    stop = Kquest::Routing::RULES.find { |r| r.ordinal == 101 }
    assert_equal(
      %w[any-phase graph_invalid stopped stop-loud],
      [stop.from, stop.event, stop.to, stop.exit],
      "the stop-loud rule follows the route row — loud-but-routed first, then the loud stop"
    )
    assert_includes(Kquest::Routing::Vocabulary::FROM_PHASES, route.from, "any-phase is a from-phase")
    assert_includes(Kquest::Routing::Vocabulary::PHASE_KINDS, route.to)
    %w[graph-remediate remediated-return].each do |label|
      assert_includes(Kquest::Routing::Vocabulary::EXIT_LABELS, label,
                      "the I30 label survives in the vocabulary")
    end
  end

  # The returns are the remediate boundary's OWN phase_complete rows (each
  # reads the newest remediate row's result through `resumes_kind`, and cites
  # the operator's ruling); an unresumable kind matches NOTHING — the decider
  # falls to the fallback stage whose apply is the loud unmatched pause — and
  # `remediate` itself is a from-phase in the retired CHECK's list.
  def test_the_return_rows_read_resumes_kind_and_the_fallback_is_loud
    Kquest::Routing::RULES
      .select { |r| r.from == "remediate" && r.exit == "remediated-return" }.each do |rule|
      assert_equal("remediate", rule.from, "rule #{rule.ordinal}: the remediate boundary's own row")
      assert_equal("phase_complete", rule.event, "rule #{rule.ordinal}: the boundary event")
      assert_match(/operator ruling 2026-12-05/, rule.evidence,
                   "the returns cite the operator's ruling")
    end
    assert_includes(Kquest::Routing::Vocabulary::FROM_PHASES, "remediate",
                    "the eleventh kind is a from-phase")
    unmatched = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
      phase_kind: "remediate", resumes_kind: "survey"
    ))
    assert_equal(:fallback, unmatched.stage,
                 "no remediate row matches an unresumable kind …")
    assert_nil(unmatched.rule, "… no rule fired — the loud unmatched pause is the Actuator's")
    resolved = Kquest::Routing.decide(Kquest::Routing::Literals.base_state(
      phase_kind: "remediate", resumes_kind: "descent-drain"
    ))
    assert_equal(99, resolved.ordinal, "the descent-drain kind resumes its own round")
  end

  # ── the migration is recorded, its down is honest on a SEEDED database ──

  def test_the_migration_is_recorded_and_the_committed_dump_carries_it
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(__dir__, "..", "..", "config", "db", "structure.sql"))
    assert_includes dump, "('#{MIGRATION}'),", "no longer the dump's last row since I01 DR-34's migration (20261206090000)"
    # the retired `ck_phases_kind`/exit-CHECK fragments are NOT asserted —
    # the kind/leg vocabulary is `Kquest::Routing::Vocabulary` now (the legs
    # test above), never the dump's bytes
  end
end

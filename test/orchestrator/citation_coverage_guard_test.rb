# frozen_string_literal: true

require_relative "../test_helper"
require "digest"
require "securerandom"
require "stringio"
require "async/redis"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"
require_relative "../support/identity_fixtures"

# The citation-coverage boundary guard — the `citation_coverage` term of the
# synthesis finisher's ONLY phase_complete row (transitions row 41,
# `synthesis → verification [citation-coverage-exit]`): the standing version
# is bound AND every citation row resolves to a STAGED source of the quest —
# ANY role — or an explicit import.
#
# I02 DR-19 (I23 `citation-index`, 2026-12-04): `role` is provenance, never a
# citation permission. The binding pass's index
# (`Kquest::Queries::ReportBinding#citation_index`) reads every
# `quest_sources` row with NO role predicate, so a briefing's `agenda`-role
# sources are citable — `[^n]` resolves and `report_bind` binds them. The
# boundary guard kept the pre-DR-19 `role = 'citable'` filter and refused the
# very reports the bind pass accepted: the live crypto quest `b43fa9be`
# paused P-NOREPORT at 2026-12-05 02:27 — six agenda citations on a bound,
# standing v2, the three zeros 0/0/0
# (notes/note-20261205T1745Z-crypto-quest-p-noreport-citation-coverage-drift.md).
# I06 DR-15: the guard reads the SAME index — one law. The remediate_phase_test
# chassis; planted rows are the sanctioned direct-insert pattern.
class CitationCoverageGuardTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @prefix = OrchestratorFixtures.redis_prefix
    @redis = OrchestratorFixtures.redis_client
    @publisher = Kquest::Orchestrator::EventPublisher.new(redis: @redis, prefix: @prefix)
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: @publisher, stderr: @stderr
    )
    @phase_id = plant_synthesis
    @citable = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                                snapshot: "the citable source body", role: "citable")
    @agenda = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                               snapshot: "the agenda source body", role: "agenda")
  end

  def teardown
    Sync { OrchestratorFixtures.cleanup_redis(@redis, @prefix) } if @redis
    @redis&.close
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def read_config = @runner.send(:read_config, quest_row)

  # The guard under test, through the runner's own guard-values class — the
  # `resolve("citation_coverage")` arm calls exactly this method.
  def covered?
    Kquest::Orchestrator::GuardValues.new(conn: conn, quest: quest_row,
                                          phase: conn[:phases].where(id: @phase_id).first,
                                          config: read_config, session_id: nil, watcher: nil)
                                       .send(:citation_coverage?)
  end

  # ── the planted rows ──

  def plant_synthesis(at: Time.now - 600)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis", round_no: 1,
                         attempt_no: 1, state: "complete", started_at: at, ended_at: at + 60,
                         created_at: at)
    conn[:phases].where(quest_id: @quest_id, kind: "synthesis").first[:id]
  end

  def session_id
    @session_id ||= conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                                           mode: "autonomous", driver: "orchestrator", model: "test-provider",
                                           started_at: Time.now - 600, created_at: Time.now - 600)
  end

  # A report version on the planted synthesis phase. `bound:` writes the
  # binding pair (the CHECK pins bound_at and binding_pass to both-or-neither).
  # Each citation is `{source_id:}` (a staged reference) or
  # `{imported: true, source_id:, import_quest_id:}` (an explicit import).
  def version(seq:, standing:, bound: true, citations: [])
    vid = IdentityFixtures.handle(:report)
    id = conn[:report_versions].insert(
      id: vid,
      user_id: @user_id, quest_id: @quest_id, version_seq: seq, synthesis_phase_id: @phase_id,
      synthesis_phase_kind: "synthesis", created_session_id: session_id, model: "test-provider",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id, report_handle: vid, version_seq: seq),
      body_sha256: Digest::SHA256.hexdigest("body v#{seq}"),
      quest_fingerprint: Digest::SHA256.hexdigest(@quest_id.to_s), standing: standing,
      bound_at: bound ? Time.now : nil, binding_pass: bound ? "i02-9/i14" : nil, created_at: Time.now
    )
    citations.each_with_index do |c, i|
      row = {user_id: @user_id, quest_id: @quest_id, report_version_id: id, ordinal: i + 1,
             imported: c.fetch(:imported, false), created_at: Time.now}
      if c[:imported]
        row[:imported_source_id] = c.fetch(:source_id)
        row[:import_source_quest_id] = c.fetch(:import_quest_id)
      else
        row[:source_id] = c.fetch(:source_id)
      end
      conn[:report_citations].insert(**row)
    end
    id
  end

  # A source staged in ANOTHER quest of the same user — tenancy lets the
  # citation FK through; the guard must not count it.
  def other_quest_source
    other_quest = OrchestratorFixtures.mint_quest(conn, user_id: @user_id, topic: "another quest")
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: other_quest,
                                     snapshot: "a source staged elsewhere", role: "citable")
                         .merge(quest_id: other_quest)
  end

  # ── the guard ──

  def test_a_bound_standing_version_citing_a_citable_staged_source_is_covered
    version(seq: 1, standing: true, citations: [{source_id: @citable[:id]}])
    assert covered?, "a citable staged source is in the index"
  end

  def test_an_agenda_staged_source_is_covered
    version(seq: 1, standing: true, citations: [{source_id: @agenda[:id]}])
    assert covered?, "I02 DR-19: role is provenance, never a citation permission — " \
                     "an agenda source is STAGED, so it is citable"
  end

  def test_a_mixed_report_citing_citable_and_agenda_sources_is_covered
    version(seq: 1, standing: true,
            citations: [{source_id: @citable[:id]}, {source_id: @citable[:id]},
                        {source_id: @agenda[:id]}, {source_id: @agenda[:id]},
                        {source_id: @agenda[:id]}])
    assert covered?, "the crypto quest's shape — citable and agenda citations on one bound report"
  end

  def test_a_source_staged_in_another_quest_is_not_covered
    elsewhere = other_quest_source
    version(seq: 1, standing: true, citations: [{source_id: @citable[:id]}, {source_id: elsewhere[:id]}])
    refute covered?, "the index is THIS quest's staged corpus"
  end

  def test_an_imported_citation_resolves_without_being_staged
    elsewhere = other_quest_source
    version(seq: 1, standing: true,
            citations: [{source_id: @citable[:id]},
                        {imported: true, source_id: elsewhere[:id], import_quest_id: elsewhere[:quest_id]}])
    assert covered?, "an explicit import resolves without a quest_sources row"
  end

  def test_an_unbound_standing_version_is_not_covered
    version(seq: 1, standing: true, bound: false, citations: [{source_id: @citable[:id]}])
    refute covered?, "the standing version must be bound"
  end

  def test_no_standing_version_is_not_covered
    version(seq: 1, standing: false, citations: [{source_id: @citable[:id]}])
    refute covered?, "no standing version — nothing to read"
  end

  # ── the boundary: the crypto quest's exact situation, end to end ──

  def test_a_complete_synthesis_with_an_agenda_citation_routes_to_verification
    version(seq: 1, standing: true, citations: [{source_id: @citable[:id]}, {source_id: @agenda[:id]}])
    phase = conn[:phases].where(id: @phase_id).first
    verdict = @runner.evaluate_boundary(quest: quest_row, phase: phase, config: read_config,
                                        event: "phase_complete")
    notes = conn[:quest_lifecycle_events].where(quest_id: @quest_id).order(:occurred_at).select_map(:note)
    failing = @runner.preview_boundary(quest_id: @quest_id).slice(:zeros, :firing_rule, :transition, :failing)
    assert_equal :entered, verdict, "#{@stderr.string}\n#{notes.join('\n')}\n#{JSON.generate(failing)}"
    latest = conn[:phases].where(quest_id: @quest_id)
                          .order(Sequel.desc(:created_at), Sequel.desc(:round_no)).first
    assert_equal "verification", latest[:kind], "row 41 citation-coverage-exit routes to verification"
    assert_equal "active", conn[:quests].where(id: @quest_id).first[:state]
    refute_includes @stderr.string, "PROCESS_BOUNDARY", "no P-NOREPORT fallback"
  end
end

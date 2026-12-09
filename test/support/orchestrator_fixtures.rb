# frozen_string_literal: true

require "securerandom"
require "digest"
require_relative "pipeline_fixtures"
require_relative "identity_fixtures"

# The orchestrator suite's fixture mint (all keyless — the mock wires ARE the
# wires; local redis/postgres are infrastructure, never credentials). Follows
# the landed PipelineFixtures tenancy-mint pattern (read-only consumed): the
# quest-leg additions live here, the shared tenancy/model/job mints stay
# PipelineFixtures'.
#
#   OrchestratorFixtures.mint_quest(conn, ...)    → quest_id (budgets + process_config)
#   OrchestratorFixtures.mint_source(conn, ...)   → source (snapshot blob + quest membership)
#   OrchestratorFixtures.redis_client             → a test-local async-redis client
#   OrchestratorFixtures.redis_prefix             → a UNIQUE test namespace (cleanup-safe)
#   OrchestratorFixtures.cleanup(conn, user_id:)  → reverse-FK teardown (the pipeline
#       sweep extended with the quest-graph + report + ladder rows)
module OrchestratorFixtures
  module_function

  # The tenancy mint: user + quest ONLY — no phase, no session row (the
  # runner's briefing-init state IS "no phases row yet", PHASE 0 note 6; the
  # pipeline mint's phase/session rows would mask it). Phase/session rows are
  # minted explicitly by the tests that need them.
  def mint_tenancy(conn, topic: "Orchestrator fixture quest", state: "active",
                   web_call_budget: 16, token_budget: 1_000_000, spend_budget_usd: 1.0,
                   process_config: {}, model_config: {},
                   theta: "balanced", stop: "scope-complete")
    user_id = conn[:users].insert(handle: "gh-#{SecureRandom.hex(6)}",
                                  github_uid: SecureRandom.uuid,
                                  username: "u#{SecureRandom.hex(6)}",
                                  name: "Orchestrator Fixture", created_at: Time.now)
    quest_id = conn[:quests].insert(
      user_id: user_id, topic: topic, state: state,
      handle: IdentityFixtures.handle(:quest),
      web_call_budget: web_call_budget, token_budget: token_budget,
      spend_budget_usd: spend_budget_usd, theta: theta, stop: stop,
      process_config: Sequel.lit("?::jsonb", JSON.generate(process_config)),
      model_config: Sequel.lit("?::jsonb", JSON.generate(model_config))
    )
    {user_id: user_id, quest_id: quest_id}
  end

  # A quest with its steering config (the budgets are the quest columns, L9;
  # process_config is the quest-local config carrier, R-060/R-064; θ and `stop`
  # are the I47 dial and terminus axis — their defaults are the columns' own,
  # so every pre-I47 caller is unchanged).
  def mint_quest(conn, user_id:, topic: "Orchestrator fixture quest", state: "active",
                 web_call_budget: 16, token_budget: 1_000_000, spend_budget_usd: 1.0,
                 process_config: {}, model_config: {},
                 theta: "balanced", stop: "scope-complete")
    quest_id = conn[:quests].insert(
      user_id: user_id, topic: topic, state: state,
      handle: IdentityFixtures.handle(:quest), web_call_budget: web_call_budget,
      token_budget: token_budget, spend_budget_usd: spend_budget_usd,
      theta: theta, stop: stop,
      process_config: Sequel.lit("?::jsonb", JSON.generate(process_config)),
      model_config: Sequel.lit("?::jsonb", JSON.generate(model_config))
    )
    quest_id
  end

  # A staged source with a snapshot blob (the anchoring target) — the
  # content-addressed row + quest membership (the ToolRig mint's shape).
  def mint_source(conn, user_id:, quest_id:, snapshot:, role: "citable",
                  title: "Fixture source")
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest(snapshot)
    Kquest::BlobUploader.store(StringIO.new(snapshot), kind: :snapshot, user: user_id,
                               source_urn: urn)
    source_id = conn[:sources].insert(
      user_id: user_id, url: "https://example.test/#{urn}",
      canonical_url: "https://example.test/#{urn}", urn: urn, title: title, role: role,
      fetched_at: Time.now, snapshot_sha256: sha, raw_sha256: sha,
      snapshot_byte_count: snapshot.bytesize
    )
    conn[:quest_sources].insert(quest_id: quest_id, source_id: source_id, user_id: user_id)
    {id: source_id, urn: urn, text: snapshot}
  end

  # An OPEN operator session row (mode interactive, driver operator) bound
  # to a phase — the RepairSession tests' shared mint (I06-RS). The phase is
  # the quest's latest row by default (sessions.phase_id is NOT NULL); the
  # session is held BY ITS ROW (ended_at NULL) until sign-off. Returns the
  # session id.
  #
  # `purpose:` is REQUIRED (I51 `briefing-pen`): a session row now records the
  # DOOR that opened it (`ck_sessions_purpose_driver` refuses an operator row
  # that does not say), and the runner serves by that column instead of reading
  # `quests.state`. A caller that cannot name its purpose is a wedge the CHECK
  # is there to catch.
  def open_operator_session(conn, user_id:, quest_id:, purpose:, phase_id: nil)
    phase_id ||= conn[:phases].where(quest_id: quest_id)
                              .order(Sequel.desc(:created_at), Sequel.desc(:id)).first
                              &.fetch(:id)
    conn[:sessions].insert(user_id: user_id, quest_id: quest_id, phase_id: phase_id,
                           mode: "interactive", driver: "operator", model: "test-provider",
                           purpose: purpose)
  end

  def redis_endpoint
    url = ENV["REDIS_URL"]
    raise "REDIS_URL must be set (an isolated, non-zero test database)" unless url

    Async::Redis::Endpoint.parse(url)
  end

  def redis_client
    Async::Redis::Client.new(redis_endpoint)
  end

  # A UNIQUE test namespace — every registry/publisher key in the suite lands
  # under it and the cleanup sweeps it (never dev's db 0 keys; the suite's
  # REDIS_URL database is flushed at boot by test_helper).
  def redis_prefix
    "kquest:test:#{SecureRandom.hex(6)}"
  end

  def cleanup_redis(client, prefix)
    pattern = "#{prefix}*"
    cursor = "0"
    loop do
      cursor, keys = client.call("SCAN", cursor, "MATCH", pattern, "COUNT", 200)
      client.call("DEL", *keys) unless keys.empty?
      break if cursor == "0" || cursor.to_i.zero?
    end
  end

  # A full-table sweep (the substrate action tests' setup_db discipline,
  # extended): for the tests whose view is GLOBAL (the launcher, the slice
  # routes) — the shared test db starts empty. The sweep's deletes roll back
  # with each test under the transactional default (I29), so it can never
  # clear another test's rows — and its callers' views are quest/graph-scoped,
  # so no blind `users` delete (D23): a fresh-per-test database is the
  # default's own law.
  def sweep_all(conn)
    conn[:report_citations].delete
    # I61 `section-drafts` (R7): the no-action FKs make a draft row block the
    # report_versions delete below — this sweep deletes report_versions FIRST
    # of every block, so the one line sits here.
    conn[:section_drafts].delete
    conn[:report_versions].delete
    conn[:report_baselines].delete # I55 `frozen-artifact`: FKs onto quests and sessions
    conn[:conflict_sources].delete
    conn[:conflicts].delete
    conn[:evidence_edges].delete
    conn[:evidence].delete
    conn[:claim_derivations].delete
    conn[:tool_calls].delete
    conn[:quest_lifecycle_events].delete
    conn[:emb_minilm_ab_384].delete
    conn[:emb_bge_m3_1024].delete
    conn[:embed_jobs].delete
    conn[:usage_events].delete
    conn[:ladder_passes].delete
    conn[:serve_receipts].delete # the citation substrate (ENTRY 2)
    conn[:chunks].delete
    conn[:quest_sources].delete
    conn[:sources].delete
    conn[:frontier_entries].delete
    conn[:chapter_claims].delete
    conn[:chapter_builds].delete # I01 DR-30 (I25): FKs onto chapters and phases
    conn[:claims].update(built_for_chapter_id: nil) # I01 DR-30 (I25): FKs onto chapters
    conn[:chapters].delete
    conn[:claims].delete
    conn[:sessions].delete
    conn[:phases].delete
    conn[:quests].delete
    nil
  end

  # Reverse-FK teardown — the pipeline sweep extended with the quest-graph
  # rows the engine/orchestrator create (the tool tests' preamble order).
  def cleanup(conn, user_id:)
    return unless user_id

    conn[:report_citations].where(user_id: user_id).delete
    # I61 `section-drafts` (R7): before the block's FIRST report_versions
    # delete (no-action FKs on created_session_id/bound_version_id).
    conn[:section_drafts].where(user_id: user_id).delete
    conn[:report_versions].where(user_id: user_id).delete
    conn[:report_baselines].where(user_id: user_id).delete # I55 `frozen-artifact`: the promise
    conn[:conflict_sources].where(user_id: user_id).delete
    conn[:conflicts].where(user_id: user_id).delete
    conn[:evidence_edges].where(user_id: user_id).delete
    conn[:evidence].where(user_id: user_id).delete
    conn[:claim_derivations].where(user_id: user_id).delete
    conn[:tool_calls].where(user_id: user_id).delete
    conn[:quest_lifecycle_events].where(user_id: user_id).delete
    conn[:emb_minilm_ab_384].where(user_id: user_id).delete
    conn[:emb_bge_m3_1024].where(user_id: user_id).delete
    conn[:embed_jobs].where(user_id: user_id).delete
    conn[:usage_events].where(user_id: user_id).delete
    # ladder_passes is NOT swept here: the ladder rungs record their PASS rows
    # INSIDE the rig lifecycle (teardown_rig runs cleanup before the caller
    # asserts), and the evidence row must survive its own rig's teardown —
    # the LadderTest teardown owns that sweep (sweep_all keeps it for the
    # global-view tests).
    conn[:serve_receipts].where(user_id: user_id).delete # the citation substrate (ENTRY 2)
    conn[:chunks].where(user_id: user_id).delete
    conn[:quest_sources].where(user_id: user_id).delete
    conn[:sources].where(user_id: user_id).delete
    conn[:frontier_entries].where(user_id: user_id).delete
    conn[:chapter_claims].where(user_id: user_id).delete
    conn[:chapter_builds].where(user_id: user_id).delete # I01 DR-30 (I25): FKs onto chapters and phases
    conn[:claims].where(user_id: user_id).update(built_for_chapter_id: nil) # I01 DR-30 (I25): FKs onto chapters
    conn[:chapters].where(user_id: user_id).delete
    conn[:claims].where(user_id: user_id).delete
    conn[:sessions].where(user_id: user_id).delete
    conn[:phases].where(user_id: user_id).delete
    conn[:quests].where(user_id: user_id).delete
    conn[:users].where(id: user_id).delete
    # The engine + tool config tables are global config data: every consumer
    # upserts its own rows; the seeds' delete+insert law re-heals at the next
    # `hanami db prepare` (the PipelineFixtures law, extended verbatim).
    conn[:llm_providers].delete
    conn[:engine_config].delete
    conn[:subagent_profiles].delete
    conn[:tool_config].delete
    conn[:web_providers].delete
    nil
  end

  # The SHARED PREAMBLE row (quest restructure stage 2, I19): every kind's
  # task text carries it at the ONE load site (PhaseContract#task_text), so
  # every contract-assembly setup that mints its own kind row mints this one
  # too — the cleanup sweep above empties tool_config (the standing law).
  PREAMBLE_ROW = "phase_task_text.system-preamble".freeze

  def seed_preamble(conn)
    conn[:tool_config].where(key: PREAMBLE_ROW).delete
    conn[:tool_config].insert(key: PREAMBLE_ROW, num_value: nil,
                              text_value: "THE SYSTEM (every work phase carries this preamble — " \
                                          "read it first).",
                              provenance: "test-minted config data")
    PREAMBLE_ROW
  end
end

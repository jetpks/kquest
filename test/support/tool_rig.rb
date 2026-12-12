# frozen_string_literal: true

# The shared tool-test rig, moved here from test/tools/texts_test.rb (I29
# `suite-isolation`, item H): a test file that other test files require is a
# shard/order hazard — `require_relative` loads a file once per PROCESS, so
# the shared class ran once in the serial suite but ONCE PER WORKER that
# loaded a requirer. As a helper (not a `*_test.rb` file) every test file is
# its own sharding unit. The module's methods keep their names and bodies
# verbatim; the frozen fixture files remain the BYTE SOURCE — this rig
# parses them at runtime and never carries a copied text.
require_relative "../test_helper"
require_relative "pipeline_fixtures"
require_relative "never_raw"

# The shared tool-test rig (the per-tool fixture tests include it). The
# frozen fixture files are the BYTE SOURCE — this rig parses them at runtime
# and never carries a copied text.
module ToolRig
  FIXTURES_DIR = File.expand_path("../../lib/kquest/tools/fixtures", __dir__)

  # The never-raw law rides EVERY ToolRig rig (I15 G1): this include makes
  # the teardown sweep + the raw-class predicate available suite-wide.
  include NeverRaw

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    # The never-raw sweep (I15 G1): every not-ok audit row this rig produced
    # carries a NON-exception error_class — the law holds across EVERY
    # ToolRig rig in the suite automatically. Runs BEFORE the deletes (a
    # rig override's `super` reaches this first).
    assert_never_raw_audit(conn[:tool_calls].where(user_id: @user_id, ok: false).to_a) if @user_id

    # The tool tests create evidence/derivations/report rows the pipeline
    # sweep predates — clear them (reverse-FK) before the shared cleanup.
    if @user_id
      conn[:report_citations].where(user_id: @user_id).delete
      # I61 `section-drafts` (R7): a draft row carries NO delete action on
      # created_session_id/bound_version_id, so it must go before the first
      # report_versions/sessions delete it would block.
      conn[:section_drafts].where(user_id: @user_id).delete
      conn[:report_versions].where(user_id: @user_id).delete
      conn[:report_baselines].where(user_id: @user_id).delete # I55 `frozen-artifact`: the promise
      conn[:evidence_edges].where(user_id: @user_id).delete
      conn[:evidence].where(user_id: @user_id).delete
      conn[:claim_derivations].where(user_id: @user_id).delete
    end
    PipelineFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # The session tenancy (the same mint the pipeline suite uses).
  def mint(web_call_budget: 16, token_budget: 1_000_000, spend_budget_usd: 1.0)
    tenancy = PipelineFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    @quest_id = tenancy[:quest_id]
    conn[:quests].where(id: @quest_id).update(
      web_call_budget: web_call_budget, token_budget: token_budget,
      spend_budget_usd: spend_budget_usd
    )
    @session = {id: tenancy[:session_id], user_id: tenancy[:user_id], quest_id: tenancy[:quest_id],
                phase_id: tenancy[:phase_id], model: "test-model", driver: "orchestrator"}
    tenancy
  end

  # The frozen line, runtime-parsed from the tool's fixture file.
  def frozen_refusal(tool, class_id)
    Kquest::Tools::Texts.frozen_refusal(tool, class_id)
  end

  # The frozen canonical ```text answer block (the answer-shape law).
  def frozen_answer(tool)
    Kquest::Tools::Texts.answer_block(tool)
  end

  def default_config
    @default_config ||= Kquest::Tools::DEFAULT_CONFIG.dup
  end

  def build_tool(name, config: nil, runner: nil)
    Kquest::Tools.build(name, conn: conn, session: @session, ledger: nil,
                        config: config || default_config, runner: runner)
  end

  # The refusal law (AC3): trigger the class with KNOWN values, byte-compare
  # the produced line against the runtime-parsed frozen line with the SAME
  # slots substituted, and prove EVERY SLOT VALUE actually renders into the
  # produced message (the completeness convention — a refusal that swallows
  # a located value is the tautology class this helper closes), plus the
  # `planted:` extra pins (breaks the circular registry hole — a token that
  # failed to hit would leave the frozen example values in both sides).
  def assert_refusal(tool, class_id, slots:, planted: [])
    produced = assert_raises(Kquest::Engine::Error) do
      yield
    end
    assert_equal Kquest::Tools::Texts.error_class(tool, class_id), produced.error_class,
                 "the census-able rule-id token is the error_class (DR-01)"
    assert_equal Kquest::Tools::Texts.refusal(tool, class_id, **slots), produced.message,
                 "byte-matched against the runtime-parsed frozen fixtures/#{tool}.md line"
    slots.each_value do |value|
      assert_includes produced.message, value.to_s,
                      "every slot value renders into the message (T-LOCATE completeness)"
    end
    planted.each { |value| assert_includes produced.message, value.to_s }
    produced
  end

  # Runs a tool call inside the reactor it needs (the wire clients are
  # fiber-native) and returns the result.
  def execute_tool(tool, **args)
    Sync { tool.execute(**args) }
  end

  # A staged source with a snapshot blob (the anchoring target) — the
  # content-addressed row + quest membership the FetchBody shape mints.
  def mint_source(snapshot:, role: "citable", title: "Fixture source", added_at: Time.now)
    require "digest"
    require "stringio"
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest(snapshot)
    Kquest::BlobUploader.store(StringIO.new(snapshot), kind: :snapshot, user: @user_id,
                               source_urn: urn)
    source_id = conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{urn}", canonical_url: "https://example.test/#{urn}",
      urn: urn, title: title, role: role, fetched_at: Time.now,
      snapshot_sha256: sha, raw_sha256: sha,
      snapshot_byte_count: snapshot.bytesize
    )
    conn[:quest_sources].insert(quest_id: @quest_id, source_id: source_id, user_id: @user_id,
                                added_at: added_at)
    {id: source_id, urn: urn, text: snapshot}
  end

  # Chunk rows over a staged source (the ENTRY 2 serving surface's data):
  # `cuts` are the test's own [byte_start, byte_end) boundaries — byte-exact
  # slices of the source's snapshot (the chunker itself is ENTRY 1's
  # already-tested machinery; the serving tests need ROWS, not a strategy
  # re-derivation). Returns the chunk rows' ids in ordinal order.
  def mint_chunks(source, cuts)
    strategy = PipelineFixtures.mint_strategy(conn)
    cuts.each_with_index.map do |(byte_start, byte_end), i|
      conn[:chunks].insert(
        source_id: source[:id], user_id: @user_id, strategy_id: strategy,
        ordinal: i + 1,
        text: source[:text].byteslice(byte_start, byte_end - byte_start),
        byte_start: byte_start, byte_end: byte_end,
        snapshot_byte_count: source[:text].bytesize
      )
    end
  end

  # Serve receipts for a staged source (the containment guard's data): the
  # rows a serving tool WOULD have written (the tools' own receipt behavior
  # is serve_receipts_test's law; the citation tests need the rows).
  def mint_receipts(source, ranges)
    Kquest::Tools::ServeReceipts.record(
      conn,
      user_id: @user_id, quest_id: @quest_id, session_id: @session.fetch(:id),
      source_id: source[:id], ranges: ranges
    )
  end

  # A staged CLAIM vector row (the near leg's data) in the LOCAL test table.
  def mint_claim_vector(claim_id, vector)
    job = PipelineFixtures.mint_embed_job(
      conn, user_id: @user_id, quest_id: @quest_id, phase_id: @session.fetch(:phase_id),
      kind: "embed", model_id: PipelineFixtures::MINILM_MODEL_ID, target_kind: "claim",
      idem_key: "embed:test:claim:#{SecureRandom.hex(4)}"
    )
    conn[:emb_minilm_ab_384].insert(
      model_id: PipelineFixtures::MINILM_MODEL_ID, model_status: "active",
      user_id: @user_id, target_kind: "claim", claim_id: claim_id,
      embedding: "[#{vector.join(',')}]", embedded_text: "fixture", job_id: job
    )
  end

  def mock_registry_config(mock_server)
    # The hermetic posture: the LOCAL test registry row points the pipeline
    # at the mock, and the DB's tool_config row names it (config data — the
    # seeds' delete+insert law re-heals at the next prepare; the cleanup
    # sweep empties the table, so UPSERT).
    PipelineFixtures.register_test_model(conn, mock_server)
    set_tool_config("tools.claim_embedding_model", text: PipelineFixtures::MINILM_MODEL_ID)
    default_config
  end

  # The tool_config upsert (the cleanup sweep empties the table; the tests
  # mint their own rows — the standing config-data law).
  # The subagent_profiles rows (config data — the cleanup sweep empties the
  # table; tests mint the day-one profiles verbatim).
  def mint_profiles
    conn[:subagent_profiles].where(name: "survey").delete
    conn[:subagent_profiles].insert(name: "survey", tools: JSON.generate(%w[status mass
      node_get neighbors search list paths source_read source_grep source_list retrieve]),
      provenance: "I05 §8 verbatim (test-minted)")
    conn[:subagent_profiles].where(name: "operator").delete
    conn[:subagent_profiles].insert(name: "operator",
      tools: JSON.generate(%w[claim_add evidence_add claim_set node_get edge_add frontier_add frontier_close
        status search list paths mass neighbors source_read source_grep source_list
        web_search web_fetch retrieve report_draft report_bind harness quest_status
        subagent_spawn subagent_status]),
      provenance: "I05 §8 verbatim (test-minted)")
    nil
  end

  def set_tool_config(key, num: nil, text: nil)
    conn[:tool_config].where(key: key).delete
    conn[:tool_config].insert(key: key, num_value: num, text_value: text,
                              provenance: "test-minted config data")
    nil
  end

  # The serve door's reachability shape (I07): the chunk_strategies rows are
  # emptied — after clearing this tenancy's chunk rows so the
  # fk_chunks_strategy FK allows it — so the door's single inline
  # construction attempt fails inside its own rescue domain and the frozen
  # terminal fallback fires. The saved rows are restored afterwards (the
  # fetch_body_test zero-rows pattern), so the worker-local state self-heals
  # regardless of test order.
  def without_chunk_strategies
    conn[:chunks].where(user_id: @user_id).delete
    strategies = []
    begin
      strategies = conn[:chunk_strategies].to_a
      conn[:chunk_strategies].delete
      yield
    ensure
      strategies.each { |row| conn[:chunk_strategies].insert(row) }
    end
  end
end

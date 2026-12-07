# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/mock_embeddings_server"
require_relative "../support/identity_fixtures"
require "kernel/sync"

# retrieve's scoping law (BACKLOG H8 / I14 G4 — the operator's RULED
# default flip): retrieve is scoped to the SESSION'S quest on every leg
# (the chunk dense leg regains the I03 quest filter the transcription
# dropped — a foreign chunk surfaced at base; its absence here is THE
# regression pin); the uuid-shaped `quest` parameter is refused;
# cross-quest is the explicit `cross_quest: true` opt-in whose foreign
# hits name their quest of origin; receipts stay session-quest-scoped.
class RetrieveScopingTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @mock = MockEmbeddingsServer.new.start
    mock_registry_config(@mock)
    @tool = build_tool("retrieve")

    # the foreign quest OF THE SAME USER (the realistic cross-quest shape)
    @foreign_quest = conn[:quests].insert(
      handle: IdentityFixtures.handle(:quest),
      user_id: @user_id, topic: "retrieve foreign quest fixture",
      web_call_budget: 16, token_budget: 1_000_000, spend_budget_usd: 1.0
    )

    # THIS quest: a chunk, a claim, and a frontier need — all vectorized
    @source = mint_source(snapshot: "the momentum passage about allocation\n")
    # the chunk's text excludes the snapshot's trailing newline (a preview
    # carrying \n would split the rendered hit line)
    @chunk = mint_chunks(@source, [[0, @source[:text].bytesize - 1]]).first
    @claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                         seq: 1, text: "the momentum claim")
    @need = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, claim_id: @claim,
      need: "the local momentum need", uncertainty: 2, relevance: 3,
      spawned_by_phase_id: @session.fetch(:phase_id)
    )

    # the FOREIGN quest: the SAME user, its own source (staged ONLY there),
    # chunk, claim, and need — identical vectors so every leg surfaces all
    @fsource_urn = "kb:src:#{Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]}"
    ftext = "the momentum foreign chunk text"
    sid = conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{@fsource_urn}",
      canonical_url: "https://example.test/#{@fsource_urn}", urn: @fsource_urn,
      title: "foreign staged source", role: "citable", fetched_at: Time.now,
      snapshot_sha256: Digest::SHA256.hexdigest(ftext),
      raw_sha256: Digest::SHA256.hexdigest(ftext),
      snapshot_byte_count: ftext.bytesize
    )
    @fsource_id = sid
    conn[:quest_sources].insert(quest_id: @foreign_quest, source_id: sid,
                                user_id: @user_id, added_at: Time.now)
    strategy = PipelineFixtures.mint_strategy(conn)
    @fchunk = conn[:chunks].insert(
      source_id: sid, user_id: @user_id, strategy_id: strategy, ordinal: 1,
      text: ftext, byte_start: 0, byte_end: ftext.bytesize,
      snapshot_byte_count: ftext.bytesize
    )
    @fclaim = PipelineFixtures.mint_claim(conn, user_id: @user_id,
                                          quest_id: @foreign_quest, seq: 1,
                                          text: "the momentum foreign claim")
    @fphase = conn[:phases].insert(user_id: @user_id, quest_id: @foreign_quest,
                                   kind: "decompose")
    @fneed = conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @foreign_quest, claim_id: @fclaim,
      need: "the foreign momentum need", uncertainty: 2, relevance: 3,
      spawned_by_phase_id: @fphase
    )

    vec = Array.new(384, 0.5)
    mint_vector("chunk", chunk_id: @chunk, idem: "embed:test:local-chunk", vec: vec)
    mint_vector("claim", claim_id: @claim, idem: "embed:test:local-claim", vec: vec)
    mint_vector("frontier_need", need_id: @need, idem: "embed:test:local-need", vec: vec)
    mint_vector("chunk", chunk_id: @fchunk, idem: "embed:test:foreign-chunk", vec: vec)
    mint_vector("claim", claim_id: @fclaim, idem: "embed:test:foreign-claim", vec: vec)
    mint_vector("frontier_need", need_id: @fneed, idem: "embed:test:foreign-need", vec: vec)
  end

  def teardown
    super
    @mock&.stop
  end

  # The emb-table vector row (the rig's mint_claim_vector shape, carried
  # to the chunk and frontier_need targets).
  def mint_vector(kind, idem:, vec:, chunk_id: nil, claim_id: nil, need_id: nil)
    job = PipelineFixtures.mint_embed_job(
      conn, user_id: @user_id, quest_id: @quest_id, phase_id: @session.fetch(:phase_id),
      kind: "embed", model_id: PipelineFixtures::MINILM_MODEL_ID, target_kind: kind,
      idem_key: idem
    )
    conn[:emb_minilm_ab_384].insert(
      model_id: PipelineFixtures::MINILM_MODEL_ID, model_status: "active",
      user_id: @user_id, target_kind: kind, chunk_id: chunk_id,
      claim_id: claim_id, need_id: need_id,
      embedding: "[#{vec.join(',')}]", embedded_text: "fixture", job_id: job
    )
  end

  def script_query
    @mock.script([{type: :embeddings, vectors: [Array.new(384, 0.5)]}])
  end

  def harness_invoke(**args)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                              config: Kquest::Engine.config(conn))
    Sync { harness.invoke(@tool, audit_name: "retrieve", **args) }
  end

  # (1) THE DEFAULT — and THE REGRESSION PIN: with identical vectors in
  # this quest and another quest of the same user, only THIS quest's hits
  # surface (the foreign chunk surfaced at base: the dense leg was
  # user-scoped only).
  def test_default_scope_returns_only_this_quests_hits
    script_query
    answer = execute_tool(@tool, query: "momentum", kinds: ["chunk", "claim"])
    assert_includes answer, @chunk.to_s
    assert_includes answer, @claim.to_s
    refute_includes answer, @fchunk.to_s,
                   "the foreign chunk's absence is the regression pin (it surfaced at base)"
    refute_includes answer, @fclaim.to_s
    refute_includes answer, " quest=", "the default path NEVER carries the token"
  end

  # (2) the uuid-shaped `quest` parameter is RETIRED; a cross_quest that
  # is not exactly true is refused with its own got:; cross_quest: false
  # IS the default scope.
  def test_quest_param_refused_and_cross_quest_strict
    assert_refusal("retrieve", "quest-param-refused",
                   slots: {got: "quest:\"#{@foreign_quest}\""},
                   planted: ["quest:", @foreign_quest.to_s]) do
      execute_tool(@tool, query: "momentum", quest: @foreign_quest.to_s)
    end
    assert_refusal("retrieve", "quest-param-refused",
                   slots: {got: "cross_quest:\"true\""},
                   planted: ["cross_quest:\"true\""]) do
      execute_tool(@tool, query: "momentum", cross_quest: "true")
    end
    script_query
    answer = execute_tool(@tool, query: "momentum", kinds: ["chunk"], cross_quest: false)
    refute_includes answer, @fchunk.to_s, "cross_quest: false is the default scope"
  end

  # (3) the OPT-IN: cross_quest: true surfaces the foreign hits and every
  # foreign line (chunk, claim, frontier_need) carries ` quest=<other>`;
  # local hits render exactly as today; the chunk token sits between the
  # urn and the byte coordinates.
  def test_cross_quest_opt_in_names_the_foreign_quest
    script_query
    answer = execute_tool(@tool, query: "momentum", kinds: %w[chunk claim frontier_need],
                          cross_quest: true)
    lines = answer.split("\n")
    foreign_lines = lines.select { |l| l.include?(" quest=#{@foreign_quest}") }
    assert_equal 3, foreign_lines.size,
                 "every foreign kind carries the token: #{lines.inspect}"
    chunk_line = foreign_lines.find { |l| l.start_with?("[chunk] ") }
    assert_match(/ \[#{Regexp.escape(@fsource_urn)}\] quest=#{@foreign_quest} bytes /,
                 chunk_line, "the chunk token sits between the urn and bytes")
    local_lines = lines.reject { |l| l.include?(" quest=#{@foreign_quest}") }
    assert_equal 3, local_lines.size
    local_lines.each { |l| refute_includes l, " quest=" }
  end

  # (4) receipts: the default path writes for local chunk hits against the
  # SESSION quest; the cross path writes for EVERY chunk hit — still
  # against the SESSION quest, never the foreign quest.
  def test_receipts_stay_session_quest_scoped_on_both_paths
    script_query
    execute_tool(@tool, query: "momentum", kinds: ["chunk"])
    rows = conn[:serve_receipts].where(user_id: @user_id).all
    assert_equal 1, rows.size
    assert_equal @quest_id, rows.first[:quest_id]
    assert_equal @source[:id], rows.first[:source_id]

    conn[:serve_receipts].where(user_id: @user_id).delete
    @mock.rearm!
    script_query
    execute_tool(@tool, query: "momentum", kinds: ["chunk"], cross_quest: true)
    rows = conn[:serve_receipts].where(user_id: @user_id).all
    assert_equal 2, rows.size, "the cross path writes receipts for every chunk hit"
    rows.each do |row|
      assert_equal @quest_id, row[:quest_id],
                   "receipts stay session-quest-scoped (a foreign receipt would be inert)"
    end
    assert rows.any? { |r| r[:source_id] == @fsource_id },
           "the foreign chunk hit's receipt lands (against the session quest)"
  end

  # (5) the query level: the session quest excludes the foreign chunk,
  # cross_quest: true includes it, and the Hit carries `quests`.
  def test_query_level_scoping_and_provenance
    bridge = Kquest::Queries::EmbedBridge.new(conn: conn, config: default_config)
    query = Kquest::Queries::RetrieveHybrid.new(conn: conn, bridge: bridge)
    script_query
    hits = Sync do
      query.search(user_id: @user_id, quest_id: @quest_id, query: "momentum",
                   kinds: ["chunk"], limit: 10)
    end
    assert_includes hits.map(&:id), @chunk
    refute_includes hits.map(&:id), @fchunk

    @mock.rearm!
    script_query
    cross = Sync do
      query.search(user_id: @user_id, quest_id: @quest_id, cross_quest: true,
                   query: "momentum", kinds: ["chunk"], limit: 10)
    end
    assert_includes cross.map(&:id), @fchunk
    foreign_hit = cross.find { |h| h.id == @fchunk }
    assert_equal [@foreign_quest], foreign_hit.quests
    local_hit = cross.find { |h| h.id == @chunk }
    assert_equal [@quest_id], local_hit.quests
  end

  # (6) the canonical demonstrates the scoping with TWO calls; the second
  # carries the opt-in.
  def test_canonical_has_two_calls_with_the_opt_in
    calls = Kquest::Tools::Texts.canonical_calls("retrieve")
    assert_equal 2, calls.size
    assert_includes calls.last, '"cross_quest": true'
  end

  # (7) through the REAL harness the refused quest param lands the
  # WORD-CLASS audit row.
  def test_real_harness_refuses_the_quest_param
    outcome = harness_invoke(query: "momentum", quest: @foreign_quest.to_s)
    assert_includes outcome[:error], "QUEST-PARAM-REFUSED"
    audit = conn[:tool_calls].where(session_id: @session[:id], tool: "retrieve")
                             .order(:seq).last
    assert_equal "QUEST-PARAM-REFUSED", audit[:error_class]
    refute_includes audit[:error_class], "::"
  end
end

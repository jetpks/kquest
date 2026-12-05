# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/pipeline_fixtures"
require_relative "../support/never_raw"

# The shared tool-test rig (the per-tool fixture tests include it). The
# frozen fixture files are the BYTE SOURCE — this rig parses them at runtime
# and never carries a copied text.
module ToolRig
  FIXTURES_DIR = File.expand_path("../../design/I05-tool-surface/artifacts/fixtures", __dir__)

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
      conn[:report_versions].where(user_id: @user_id).delete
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

# The fixture-texts loader's own tests (I14 Part 2 / AC2): the census, the
# canonical calls, the substitution law's loud failure, spot byte-matches,
# and the §3.9 success notes byte-pinned against DESIGN.md §3.9 parsed at
# runtime (the landed I13 pinned-constants pattern).
class TextsTest < Minitest::Test
  include ToolRig

  DESIGN = File.expand_path("../../design/I05-tool-surface/DESIGN.md", __dir__)

  def test_loader_census_27_tools_80_refusal_sections
    assert_equal 27, Kquest::Tools::Texts.tool_names.size
    # 26 → 27 / 77 → 80 (I05 DR-16, the map made readable): the 27th tool
    # frontier_list — one NEW section (filed-invalid; its cursor refusal is
    # list's frozen line, borrowed — no second copy) and two NEW sections on
    # frontier_add (unknown-chapter, chapter-retired — byte-identical to
    # frontier_file's two; the one-call pose-and-file form). 77 + 1 + 2 = 80.
    # 76 → 77 (I05 DR-14, the stage-2 live observation on quest 58020251):
    # one NEW section on report_draft — version-not-draft, the nil-draft
    # crash taught at the tool (the v1 label parsed, an explicit version
    # never created). 76 + 1 = 77.
    # 73 → 76 (quest restructure stage 2, I21 `explore-survey`): three NEW
    # sections on frontier_close — the filed note's law (closure-note-
    # required, closure-note-forbidden, closure-type-unknown; I05 DR-13).
    # 73 + 3 = 76.
    # 59 → 65 (quest restructure stage 2, I19 `settle`): the 26th tool
    # frontier_file — six NEW sections (unknown-node, the eighth byte-
    # identical copy of the ONE node-address law; reason-empty; entry-
    # closed; unknown-chapter; chapter-retired; already-beside). 59 + 6 = 65.
    # 65 → 73 (quest restructure stage 2, I20 `corroborate`): eight NEW
    # sections on two existing tools — evidence_add (independence-unknown,
    # independence-of-required, independence-of-forbidden, independence-of-
    # self, relation-unknown) and edge_add (kind-unknown, lines-required,
    # restatement-one-parent). 65 + 8 = 73.
    # 57 → 59 (I15 never-raw): two NEW refusal sections — tool-failure
    # (harness, the I15 never-raw backstop — BACKLOG H0) and empty-fetch
    # (web_fetch — BACKLOG H9). PLUS the one NEW `### answer:` segment
    # (source_grep zero-matches — the RULED-IN explicit zero-match answer),
    # a new section KIND that the census counts separately, never as a
    # refusal. 57 + 2 = 59.
    # 52 → 57 (I14 addressing-hygiene): five NEW sections — invalid-cursor
    # (list, the ONE cursor law; search/source_list borrow it, no second
    # copy), types-invalid (neighbors), evidence-id (node_get),
    # unknown-node (frontier_close — the SEVENTH byte-identical copy; its
    # raise site had no frozen section), quest-param-refused (retrieve);
    # source_read's window-beyond-eof → mismatched-chunk-owner is the ONE
    # declared rename (count-neutral). 52 + 5 = 57.
    # 51 → 52: the 2026-11-30 claim-text byte cap (the live 2026-11-29
    # passage-length claim blew PG::ProgramLimitExceeded on
    # uq_claims_quest_canonical — index row 2752 > btree v4 max 2704);
    # claim_add gains text-too-long (borrowed by claim_set and the
    # evidence_add fused leg — the terminal-shape borrow precedent).
    # 50 → 51: the 2026-11-29 retrieval shakedown gave source_grep real Ruby
    # regex semantics (the RE in grep is regular expression — the live
    # agent's alternations silently returned empty under the escape-law) and
    # pattern-invalid teaches the unusable-pattern domain (invalid syntax,
    # catastrophic backtracking past the per-chunk time bound).
    # 50 → 49 → 50: the 2026-11-29 shakedown stop-loud added edge_add's
    # dual-arm refusal (the write-time mirror of claim_set's — a
    # derives_from edge onto a terminal-bearing claim must refuse, not
    # reach the boundary).
    # 49's arithmetic: the byte-citation flip (ENTRY 2) nets ZERO.
    # evidence_add loses the three retired verbatim-span classes
    # (unanchored-span, span-beyond-snapshot, span-offset-mismatch) and
    # gains unread-range + invalid-range (−3 +2); duplicate-span →
    # duplicate-range (a successor, count-neutral); source_read loses
    # offset-beyond-eof and gains the renamed mismatched-chunk-owner
    # (a successor,
    # count-neutral) + unchunked-source (+1); non-sliced-read/
    # pattern-required re-taught (count-neutral); the other 25 tools
    # unchanged. 49 − 3 + 2 + 1 = 49, +1 dual-arm = 50.
    assert_equal 80, Kquest::Tools::Texts.tool_names
                          .sum { |n| Kquest::Tools::Texts.refusal_classes(n).size }
  end

  def test_every_tool_carries_a_canonical_call
    Kquest::Tools::Texts.tool_names.each do |name|
      refute_empty Kquest::Tools::Texts.canonical_calls(name), "fixtures/#{name}.md"
    end
  end

  def test_unknown_refusal_class_raises_loudly
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("claim_add", "no-such-class") }
    assert_raises(StandardError) { Kquest::Tools::Texts.refusal("no_such_tool", "unknown-node") }
  end

  def test_missing_slot_raises_loudly
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("edge_add", "unknown-node") }
  end

  def test_byte_match_spot_checks
    # Token-form checks (I07 template law): the frozen line carries %{key}
    # tokens; the render replaces exactly those tokens — every spot check
    # names a TOKEN, never a regex over prose.
    line = frozen_refusal("edge_add", "unknown-node")
    assert_includes line, "%{id}"
    assert_equal line.gsub("%{id}") { "K9" },
                 Kquest::Tools::Texts.refusal("edge_add", "unknown-node", id: "K9")

    line = frozen_refusal("web_fetch", "duplicate-fetch")
    assert_includes line, "%{src}"
    assert_includes line, "%{title}"
    assert_equal line.gsub("%{src}") { "C1" }.gsub("%{title}") { "A page" },
                 Kquest::Tools::Texts.refusal("web_fetch", "duplicate-fetch",
                                              src: "C1", title: "A page")

    # I23 (I05 DR-15): the line gained the %{section} token — the spot
    # check names every token the frozen line carries.
    line = frozen_refusal("report_bind", "ordinal-unbound")
    assert_includes line, "%{section}"
    assert_equal line.gsub("%{ordinal}") { "[^3]" }
                     .gsub("%{section}") { 'in section "ch1"' }
                     .gsub("%{corpus}") { "holds 2 sources (ordinals 1..2" }
                     .gsub("%{imports}") { "holds 1 more" },
                 Kquest::Tools::Texts.refusal("report_bind", "ordinal-unbound",
                                              ordinal: "[^3]", section: 'in section "ch1"',
                                              corpus: "holds 2 sources (ordinals 1..2",
                                              imports: "holds 1 more")
  end

  # The template law's mechanical sweep (I07): EVERY refusal class renders
  # with a synthetic hash of exactly its own tokens — the render raises
  # nothing, leaves no %{ residue, and no frozen line carries a % outside a
  # well-formed %{token} reference (a stray % would break the format render).
  def test_every_refusal_class_renders_with_synthetic_slots
    Kquest::Tools::Texts.tool_names.each do |tool|
      Kquest::Tools::Texts.refusal_classes(tool).each do |class_id|
        line = Kquest::Tools::Texts.frozen_refusal(tool, class_id)
        tokens = line.scan(/%\{([a-z_0-9]+)\}/).flatten.map(&:to_sym).uniq
        synthetic = tokens.to_h { |key| [key, "x-#{key}-x"] }
        rendered = Kquest::Tools::Texts.refusal(tool, class_id, **synthetic)
        refute_includes rendered, "%{",
                        "#{tool}:#{class_id} rendered with %{ residue — a token failed to hit"
        tokens.each do |key|
          assert_includes rendered, "x-#{key}-x",
                          "#{tool}:#{class_id} token #{key} did not render"
        end
        residual = line.gsub(/%\{[a-z_0-9]+\}/, "")
        refute_includes residual, "%",
                        "#{tool}:#{class_id} carries a literal % outside a %{token} reference"
      end
    end
  end

  def test_harness_fixture_carries_the_four_landed_texts
    assert_equal %w[tool-deadline tool-failure unknown-tool write-guard], Kquest::Tools::Texts.refusal_classes("harness").sort
  end

  def test_success_notes_byte_pinned_against_design_39
    design = File.read(DESIGN)
    section = design.split("### 3.9 ").fetch(1)
    bare = section[/`\(satisfies nothing[^\n`]*`/].delete_prefix("`").delete_suffix("`")
    unreferenced = section[/`\(unreferenced[^\n`]*`/].delete_prefix("`").delete_suffix("`")
    coercion = section[/`\(coerced [^\n`]*`/].delete_prefix("`").delete_suffix("`")
    dedup = section[/`dedup candidates: \[K<m>[^\n`]*`/].delete_prefix("`").delete_suffix("`")
    budget = section[/`web_calls=<used>\/<cap>`/]
    cap_note = section[/`\(capped at <n> rows[^\n`]*`/].delete_prefix("`").delete_suffix("`")
    overlap = section[/`\(overlaps [^\n`]*`/].delete_prefix("`").delete_suffix("`")

    assert_equal bare, Kquest::Tools::Texts.bare_note
    assert_equal unreferenced, Kquest::Tools::Texts.unreferenced_note
    assert_equal coercion.sub("<what>", "terminal:string→object"),
                 Kquest::Tools::Texts.coercion_note("terminal:string→object")
    assert_equal dedup.sub("[K<m> (near_dup, cosine 0.82)]", "[K3 (near_dup, cosine 0.81)]"),
                 Kquest::Tools::Texts.dedup_candidates_note("K3 (near_dup, cosine 0.81)")
    assert_equal "web_calls=42/1400", Kquest::Tools::Texts.budget_echo_note(used: 42, cap: 1400)
    assert_includes budget, "web_calls=<used>/<cap>"
    assert_equal cap_note.sub("<n>", "50").sub("<last-id>", "K50"),
                 Kquest::Tools::Texts.cap_note(n: 50, last_id: "K50")
    assert_equal overlap.sub("<E>", "E7").sub("<s>–<e>", "4010–4057"),
                 Kquest::Tools::Texts.overlap_note("E7, bytes 4010–4057"),
                 "the overlap note is byte-pinned against DESIGN.md §3.9 (the landed pattern)"
  end

  def test_error_class_is_the_census_token
    assert_equal "DUPLICATE-LABEL", Kquest::Tools::Texts.error_class("claim_add", "duplicate-label")
    assert_equal "NON-SLICED-READ", Kquest::Tools::Texts.error_class("source_read", "non-sliced-read")
    assert_equal "MODEL-NAME-REFUSED", Kquest::Tools::Texts.error_class("retrieve", "model-name-refused")
  end
end

# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/tool_rig"

# THE EQUIVALENCE PROOF, FROZEN (I70 `console-compose` AC2 / Grounds §G5-D9):
# `ReportBinding#resolve?` EQUALS `bind`'s success boolean — body by body,
# over the frozen case families. I64 R8b: the resolve pass IS the binder's
# pass — ONE law for semantics, held by MEASUREMENT (this corpus), never
# prose. The cost half rides the same file: over a PILOT-SHAPED plant ONE
# `SectionDrafts#call` runs with ZERO `citation_index` invocations and ONE
# manifest-phase read, and every `citations_resolve` cell value equals the
# base-law boolean derived through `bind` (VALUES_EQUAL).
#
# Sentinel RESOLVE_OK prints from a fully green run of THIS FILE only
# (the Minitest.after_run idiom — quest_console_index_test.rb:32's shape),
# column zero, with the MEASURED reader-level counters.
class ReportBindingResolveTest < Minitest::Test
  include ToolRig

  RUN_RESULTS = []
  CASES = []
  COST = {}

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @query = Kquest::Queries::ReportBinding.new(conn: conn)
  end

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && COST[:index_calls]
      puts "RESOLVE_OK cases=#{CASES.size} index_calls=#{COST[:index_calls]} " \
           "manifest_reads=#{COST[:manifest_reads]}"
      $stdout.flush
    end
  end

  # ── the corpus harness ────────────────────────────────────────────────

  # bind's boolean, the base law the reader ran before the seam: success
  # true, a refusal (Kquest::Engine::Error) false.
  def bind_boolean(body)
    @query.bind(user_id: @user_id, quest_id: @quest_id, version_row: nil,
                phase_id: @session[:phase_id], body: body)
    true
  rescue Kquest::Engine::Error
    false
  end

  # ONE equivalence case: resolve? EQUALS bind's boolean for the body.
  def assert_resolves_like_bind(name, body)
    want = bind_boolean(body)
    got = @query.resolve?(user_id: @user_id, quest_id: @quest_id,
                          phase_id: @session[:phase_id], body: body)
    assert_equal want, got, "#{name}: resolve? must equal bind's success boolean"
    CASES << name
    want
  end

  def stage_corpus(n)
    n.times.map { |i| mint_source(snapshot: "corpus snapshot #{i}", title: "Source #{i + 1}",
                                  added_at: Time.now - 600 + i) }
  end

  # The import manifest rides the synthesis phase's result (the entries the
  # reader's pass consumes — minted by TOOLING, never by the model).
  def mint_manifest(entries)
    conn[:phases].where(id: @session[:phase_id])
                 .update(result: Sequel.lit("?::jsonb", JSON.generate(entries)))
  end

  # An IMPORTED source: in the user's tenancy, deliberately NOT staged into
  # this quest (an ordinal beyond the corpus can only resolve through the
  # manifest's by-urn lookup).
  def mint_imported_source
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    snapshot = "the imported source's snapshot"
    sha = Digest::SHA256.hexdigest(snapshot)
    conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{urn}",
      canonical_url: "https://example.test/#{urn}", urn: urn, title: "Imported source",
      role: "citable", fetched_at: Time.now, snapshot_sha256: sha, raw_sha256: sha,
      snapshot_byte_count: snapshot.bytesize
    )
    urn
  end

  # ── the frozen case families (Grounds §G5-D9) ─────────────────────────

  def test_n_equals_count_binds
    stage_corpus(2)
    assert_resolves_like_bind("first ordinal", "[^1] resolves.")
    assert_resolves_like_bind("ordinal equal to the count", "[^2] resolves.")
    assert_resolves_like_bind("both in one body", "[^1] and [^2] resolve.")
  end

  def test_beyond_the_corpus_without_a_manifest_entry_refuses
    stage_corpus(2)
    assert_resolves_like_bind("count+1 with no manifest entry", "[^3] does not.")
    assert_resolves_like_bind("far beyond both spaces", "[^9] does not.")
  end

  def test_beyond_the_corpus_with_a_manifest_entry_binds_imported
    stage_corpus(2)
    urn = mint_imported_source
    mint_manifest([{ "ordinal" => 3, "source_urn" => urn, "from_quest" => @quest_id }])
    assert_resolves_like_bind("imported ordinal, urn exists", "[^3] imports.")
  end

  def test_a_manifest_entry_with_a_missing_urn_refuses_with_the_frozen_text
    stage_corpus(2)
    mint_manifest([{ "ordinal" => 3, "source_urn" => "kb:src:absenturn0",
                     "from_quest" => @quest_id }])
    error = assert_raises(Kquest::Engine::Error) do
      @query.bind(user_id: @user_id, quest_id: @quest_id, version_row: nil,
                  phase_id: @session[:phase_id], body: "[^3] imports.")
    end
    assert_includes error.message, "no source with urn ", "the frozen refusal text"
    assert_equal false, assert_resolves_like_bind("imported ordinal, urn MISSING", "[^3] imports.")
  end

  def test_the_empty_and_whitespace_deliverable_binds_trivially
    stage_corpus(1)
    assert_resolves_like_bind("empty deliverable", "")
    assert_resolves_like_bind("whitespace deliverable", "   ")
  end

  def test_alias_markers_stand_beside_resolving_numeric_tokens
    stage_corpus(2)
    assert_resolves_like_bind("an evidence alias beside [^1]", "[^E37] and [^1] resolve.")
    assert_resolves_like_bind("claim, chapter and handle aliases beside [^2]",
                              "[^K12] [^C3] [^kq:quest-AbCdEfGh12:claim-AbCdEfGh12] and [^2].")
    assert_resolves_like_bind("an alias beside an UNRESOLVABLE ordinal",
                              "[^E37] and [^9] do not.")
  end

  def test_non_marker_literals_keep_the_numeric_grammar
    stage_corpus(2)
    assert_resolves_like_bind("[^note] is a literal, [^1] resolves", "[^note] and [^1].")
    assert_resolves_like_bind("[^n] is a literal, [^2] resolves", "[^n] and [^2].")
  end

  def test_beyond_both_spaces_refuses
    stage_corpus(1)
    assert_resolves_like_bind("beyond both spaces", "[^5] does not.")
  end

  def test_the_zero_ordinal_binds_the_last_source_the_landed_arm
    # The landed negative-index arm, matched EXACTLY (never "fixed"): bind's
    # guard is `n <= index.size`, so `0 <= count` is always true and [^0]
    # reads index[-1] — the LAST source. resolve? follows the same law.
    stage_corpus(2)
    assert_resolves_like_bind("the zero ordinal (the landed arm)", "[^0] binds the last.")
  end

  def test_duplicate_and_unsorted_ordinals
    stage_corpus(2)
    assert_resolves_like_bind("duplicates, unsorted, in range", "[^2] then [^1] then [^2].")
    assert_resolves_like_bind("duplicates, unsorted, out of range", "[^3] then [^1] then [^3].")
  end

  def test_an_empty_quest_resolves_only_through_the_manifest
    # count = 0 — no sources staged. NOTE the law boundary: bind's guard is
    # `n <= index.size`, so a [^0] body on an EMPTY corpus would read
    # index[-1] of an empty array (a NoMethodError, not an Engine::Error —
    # no success boolean exists there, so the corpus plants [^0] only over a
    # non-empty count; resolve? follows the literal law).
    urn = mint_imported_source
    mint_manifest([{ "ordinal" => 1, "source_urn" => urn, "from_quest" => @quest_id }])
    assert_resolves_like_bind("empty quest, ordinal inside the manifest", "[^1] imports.")
    assert_resolves_like_bind("empty quest, ordinal beyond count AND manifest", "[^2] does not.")
  end

  def test_an_empty_quest_without_a_manifest_refuses_every_ordinal
    assert_resolves_like_bind("empty quest, no manifest, [^1]", "[^1] does not.")
  end

  # ── the reader-level cost regressions (the pilot-shaped plant) ────────

  def test_one_section_drafts_call_resolves_without_the_index
    stage_corpus(300)
    # 30 DISTINCT deliverables (the pilot shape): every fifth cites an
    # ordinal beyond the 300-source corpus — the false arm rides the plant
    # too — and the empty body rides the reader's nil arm.
    bodies = 30.times.map do |i|
      tail = i % 5 == 0 ? " and [^400]." : "."
      "the deliverable for stage #{i} cites [^#{i + 1}]#{tail}"
    end
    bodies << ""
    bodies.each_with_index do |body, i|
      # the EMPTY-deliverable row rides `working:` (the region CHECK's own
      # law — a row has ONE non-empty region); its resolve cell is the nil arm
      conn[:section_drafts].insert(user_id: @user_id, quest_id: @quest_id,
                                   stage_key: "stage-#{i}", deliverable: body,
                                   working: body.strip.empty? ? "the container notes" : nil,
                                   revision: 1)
    end

    record = {index_calls: 0, index_rows: 0, manifest_reads: 0}
    payload = with_binding_spies(record) do
      Kquest::Queries::SectionDrafts.new(conn: conn).call(quest_id: @quest_id, user_id: @user_id)
    end

    assert_equal 0, record[:index_calls], "ZERO citation_index invocations — the resolve is a COUNT"
    assert_equal 0, record[:index_rows], "no index row payload is ever fetched"
    assert_equal 1, record[:manifest_reads], "ONE manifest-phase read per SectionDrafts#call"
    COST[:index_calls] = record[:index_calls]
    COST[:index_rows] = record[:index_rows]
    COST[:manifest_reads] = record[:manifest_reads]

    cells = payload[:unplaced]
    assert_operator cells.size, :>=, 25, "the pilot shape: >= 25 distinct deliverables resolve"
    # VALUES_EQUAL: every cell's citations_resolve equals the base-law
    # boolean derived through bind (the nil arm stays nil).
    cells.each do |cell|
      want = cell[:deliverable].strip.empty? ? nil : bind_boolean(cell[:deliverable])
      if want.nil?
        assert_nil cell[:citations_resolve], "#{cell[:key]}: the nil arm (nil deliverable → nil cell)"
      else
        assert_equal want, cell[:citations_resolve], cell[:key]
      end
    end
    COST[:values_equal] = 1
  end

  private

  # Counting spies over the class (restored on block exit — the alias
  # dance, process-safe; the console-profile.rb precedent's prepend shape
  # is its one-shot twin).
  def with_binding_spies(record)
    klazz = Kquest::Queries::ReportBinding
    klazz.alias_method :__landed_citation_index, :citation_index
    klazz.define_method(:citation_index) do |*args, **kw, &block|
      record[:index_calls] += 1
      rows = __landed_citation_index(*args, **kw, &block)
      record[:index_rows] += rows.size
      rows
    end
    klazz.alias_method :__landed_import_manifest, :import_manifest
    klazz.define_method(:import_manifest) do |*args, **kw, &block|
      record[:manifest_reads] += 1
      __landed_import_manifest(*args, **kw, &block)
    end
    yield
  ensure
    klazz.remove_method :citation_index
    klazz.alias_method :citation_index, :__landed_citation_index
    klazz.remove_method :__landed_citation_index
    klazz.remove_method :import_manifest
    klazz.alias_method :import_manifest, :__landed_import_manifest
    klazz.remove_method :__landed_import_manifest
  end
end

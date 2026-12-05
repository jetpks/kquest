# frozen_string_literal: true

require_relative "../support/tool_rig"

# The zero-match answer's rig (I15 G5 — the RULED-IN explicit zero-match
# answer): a grep with no matches answers EXACTLY the frozen `### answer:`
# segment (a SUCCESS outcome — ok: true, no error_class), serves NO bytes,
# writes NO receipt, and obeys the template law; a matching pattern still
# serves parcels (the control). The law: the answer TEACHES, it never
# serves.
class SourceGrepZeroMatchTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../design/I05-tool-surface/artifacts/fixtures/source_grep.md", __dir__)

  def setup
    mint
    @snapshot = (1..12).map { |i| "zero line #{i}: the filler body" }.join("\n") + "\n"
    @source = mint_source(snapshot: @snapshot)
    @chunks = mint_chunks(@source, @snapshot.lines.map do |line|
      pos = @snapshot.index(line)
      [pos, pos + line.bytesize]
    end)
    @tool = build_tool("source_grep")
  end

  # ── (1) the answer is EXACTLY the frozen segment ────────────────────────

  def test_zero_matches_answer_exactly_the_frozen_segment
    answer = execute_tool(@tool, src: "C1", pattern: "no-such-pattern-anywhere")

    assert_instance_of String, answer, "the answer is SERVED as a String"
    assert_equal Kquest::Tools::Texts.answer("source_grep", "zero-matches",
                                             pattern: "no-such-pattern-anywhere",
                                             src: "C1", urn: @source[:urn]),
                 answer, "byte-equal to the runtime-parsed frozen answer segment"
    assert_includes answer, "nothing was served (no receipt)"
    assert_includes answer, @source[:urn], "the urn locates the corpus source"
  end

  # ── (2) the answer never serves: no receipt, ever ───────────────────────

  def test_the_zero_match_answer_writes_no_receipt_a_match_writes_them
    execute_tool(@tool, src: "C1", pattern: "no-such-pattern-anywhere")
    assert_equal 0, conn[:serve_receipts].where(source_id: @source[:id]).count,
                 "the zero-match call wrote NO receipt (it serves no bytes)"

    # the control on ANOTHER source: a matching call writes its receipts
    other = mint_source(snapshot: "the matched word lives here\n")
    mint_chunks(other, [[0, other[:text].bytesize]])
    execute_tool(@tool, src: "C2", pattern: "matched")
    assert_operator conn[:serve_receipts].where(source_id: other[:id]).count, :>, 0,
                   "a matching call writes its receipts (the law is zero-match-specific)"
  end

  # ── (3) the real harness audits a SUCCESS ──────────────────────────────

  def test_through_the_real_harness_the_zero_match_call_is_a_success
    Sync do
      ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
      config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
      supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
      supervisor.live_sessions.add(@session.fetch(:id))
      harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                                config: config,
                                                write_guard: supervisor.write_guard_for(@session))
      outcome = harness.invoke(build_tool("source_grep"), audit_name: "source_grep",
                                                          src: "C1",
                                                          pattern: "no-such-pattern-anywhere")

      assert_instance_of String, outcome, "the answer rides the SUCCESS path (no {error:})"
      row = conn[:tool_calls].where(session_id: @session.fetch(:id), tool: "source_grep")
                             .order(:seq).last
      assert_equal true, row[:ok], "ok: true — the answer is a success outcome"
      assert_nil row[:error_class], "no error_class on a success"
      # jsonb round-trips as a raw JSON string on this connection (the
      # tool_harness_test pattern: string keys)
      result = row[:result]
      result = JSON.parse(result) if result.is_a?(String)
      result ||= {}
      assert_equal false, result["is_error"], "result.is_error: false"
      assert_equal outcome, result["content"], "the answer is the served content"
    end
  end

  # ── (4) the template law + the one-copy law ─────────────────────────────

  def test_the_answer_segment_obeys_the_template_law_and_is_one_copy
    segment = Kquest::Tools::Texts.answer_segment("source_grep", "zero-matches")

    tokens = segment.scan(/%\{([a-z_0-9]+)\}/).flatten.map(&:to_sym).uniq.sort
    assert_equal %i[pattern src urn], tokens, "the %{pattern} %{src} %{urn} tokens only"
    residual = segment.gsub(/%\{[a-z_0-9]+\}/, "")
    refute_includes residual, "%", "no stray % outside a well-formed token"

    rendered = Kquest::Tools::Texts.answer("source_grep", "zero-matches",
                                           pattern: "p", src: "s", urn: "u")
    refute_includes rendered, "%{", "the render leaves no residue"
    assert_raises(KeyError) { Kquest::Tools::Texts.answer("source_grep", "zero-matches") }

    error = assert_raises(KeyError) do
      Kquest::Tools::Texts.answer_segment("source_read", "zero-matches")
    end
    assert_includes error.message, "no frozen answer segment",
                    "no second copy on another tool"

    text = File.read(FIXTURE)
    assert_equal 1, text.scan(/^### answer:/).size,
                 "exactly ONE `### answer:` section in source_grep.md"
    section = text.split(/^### answer: zero-matches\n/).fetch(1).split(/^### /).first
    assert_equal 1, section.scan(/^```text\n/).size,
                 "the answer section carries EXACTLY ONE ```text block"
    assert_equal 1, section.scan(/^EVIDENCE:/).size,
                 "the answer section carries EXACTLY ONE EVIDENCE line"
  end

  # ── (5) the parcel block is STILL the canonical answer shape ───────────

  def test_answer_block_stays_the_canonical_parcel_block
    assert_equal Kquest::Tools::Texts.answer_block("source_read"),
                 Kquest::Tools::Texts.answer_block("source_grep"),
                 "the canonical ```text block is untouched (the I14 chunk-owner pin holds)"
    refute_equal Kquest::Tools::Texts.answer_segment("source_grep", "zero-matches"),
                 Kquest::Tools::Texts.answer_block("source_grep"),
                 "the answer segment is NOT the parcel block"
  end

  # ── (6) the control: a matching pattern still serves parcels ──────────

  def test_a_matching_pattern_still_serves_parcels
    text = execute_tool(@tool, src: "C1", pattern: "filler")

    assert_operator text.scan(/^chunk /).size, :>=, 1, "parcels render as before"
    assert_includes text, "src=C1", "the parcel header carries the src token"
    assert_operator conn[:serve_receipts].where(source_id: @source[:id]).count, :>, 0
  end
end

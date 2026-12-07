# frozen_string_literal: true

require_relative "../support/tool_rig"

# source_grep — pattern → the chunk windows containing the matches ± context
# chunks; adjacent served chunks MERGE into windows; the parcels render with
# their absolute byte ranges (the source_read law's exact shape).
class SourceGrepTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../design/I05-tool-surface/artifacts/fixtures/source_grep.md", __dir__)

  def setup
    mint
    lines = (1..20).map { |i| "line #{i}: filler" }
    lines[9] = "line 10: the Brinson passage lives here"
    lines[11] = "line 12: another Brinson mention"
    @snapshot = lines.join("\n") + "\n"
    @source = mint_source(snapshot: @snapshot)
    @chunks = mint_chunks(@source, line_cuts(@snapshot))
    @tool = build_tool("source_grep")
  end

  # One chunk per line ([start, end) half-open byte cuts).
  def line_cuts(snapshot)
    pos = 0
    snapshot.lines.map do |line|
      cut = [pos, pos + line.bytesize]
      pos += line.bytesize
      cut
    end
  end

  def chunk(i) = @chunks[i].to_s

  def start_of(i) = @snapshot.lines[0...i].sum(&:bytesize)

  def test_matches_serve_chunk_windows_with_their_byte_ranges
    text = execute_tool(@tool, src: "C1", pattern: "Brinson", context: 1)
    # matches at chunks 9 and 11; context 1 → served 8..12 and 10..12 = merged 8..12
    assert_includes text, "chunk #{chunk(9)} src=C1 bytes [#{start_of(9)},#{start_of(10)})\n" \
                          "line 10: the Brinson passage lives here"
    assert_includes text, "chunk #{chunk(11)}", "the second match's window is in the answer"
    assert_equal 5, text.scan(/^chunk /).size, "chunks 8..12 merged into ONE window"
  end

  def test_ignore_case
    lines = (1..5).map { |i| "line #{i}" }
    lines[2] = "line 3: BRINSON upper"
    snapshot = lines.join("\n") + "\n"
    minted = mint_source(snapshot: snapshot) # C2
    mint_chunks(minted, line_cuts(snapshot))
    text = execute_tool(@tool, src: "C2", pattern: "brinson", ignore_case: true)
    assert_includes text, "line 3: BRINSON upper"
  end

  def test_context_defaults_to_zero_chunks
    text = execute_tool(@tool, src: "C1", pattern: "Brinson")
    assert_equal 2, text.scan(/^chunk /).size, "no context: only the matching chunks serve"
  end

  def test_zero_matches_answer_explicitly
    # The RULED-IN frozen answer (I15 E, the zero-match law): an explicit
    # success-side teaching answer — never the silent empty string; it
    # serves no bytes and writes no receipt.
    assert_equal Kquest::Tools::Texts.answer("source_grep", "zero-matches",
                                             pattern: "no-such-pattern-anywhere",
                                             src: "C1", urn: @source[:urn]),
                 execute_tool(@tool, src: "C1", pattern: "no-such-pattern-anywhere")
  end

  def test_unknown_source_refusal_byte_matched
    assert_refusal("source_grep", "unknown-source", slots: {src: "C99"}, planted: ["C99"]) do
      execute_tool(@tool, src: "C99", pattern: "x")
    end
  end

  def test_pattern_required_refusal_byte_matched
    assert_refusal("source_grep", "pattern-required", slots: {}, planted: []) do
      execute_tool(@tool, src: "C1", pattern: "")
    end
  end

  # ── real regex semantics (the 2026-11-29 shakedown law: the RE in grep is
  # regular expression — the live agent's alternations silently returned
  # empty under the I05 Regexp.escape'd-literal law; alternation and
  # character classes are the named regressions) ──────────────────────────

  def test_alternation_patterns_match_across_disjuncts
    text = execute_tool(@tool, src: "C1", pattern: "nomatch|Brinson|also-no")
    assert_includes text, "the Brinson passage lives here"
    assert_equal 2, text.scan(/^chunk /).size, "both Brinson lines hit via the disjunction"
  end

  def test_character_classes_and_anchors_match
    text = execute_tool(@tool, src: "C1", pattern: "line 1[0-2]:")
    assert_includes text, "line 10:"
    assert_equal 3, text.scan(/^chunk /).size, "lines 10, 11, 12 hit via the class"

    anchored = execute_tool(@tool, src: "C1", pattern: "^line 10:.*here$")
    assert_includes anchored, "the Brinson passage lives here", "anchors compose"
  end

  def test_pattern_invalid_refusal_byte_matched_on_bad_syntax
    bad = "([unclosed"
    reason = begin
      Regexp.new(bad)
      flunk "the fixture's bad pattern must not compile"
    rescue RegexpError => e
      e.message
    end
    assert_refusal("source_grep", "pattern-invalid",
                   slots: {pattern: bad, reason: reason, timeout: "#{Kquest::Tools::SourceGrep::REGEX_TIMEOUT}s"},
                   planted: [bad, "#{Kquest::Tools::SourceGrep::REGEX_TIMEOUT}s"]) do
      execute_tool(@tool, src: "C1", pattern: bad)
    end
  end

  # NOTE — the per-regex Regexp.timeout (REGEX_TIMEOUT) has no semantic
  # test: every classic catastrophic-backtracking pattern tried
  # ((a+)+$, (a|aa)+$, (a*)*b, (a|ab)+c, (a+)\1+b, …) completes instantly
  # under this Ruby's Onigmo — its repeat-failure memoization resists the
  # textbook ReDoS shapes at chunk scale. The timeout stays in the code as
  # defense-in-depth for whatever pattern defeats the memoizer; the
  # pattern-invalid CLASS is pinned by the compile-time test above.
  def test_regex_timeout_is_a_bounded_positive_budget
    assert_operator Kquest::Tools::SourceGrep::REGEX_TIMEOUT, :>, 0
    assert_operator Kquest::Tools::SourceGrep::REGEX_TIMEOUT, :<=, 1,
                     "the match budget stays inside the tool-deadline regime"
  end

  # The serve door (I07): grep over a staged, chunkless source SERVES — the
  # seam constructed the chunks inline, receipts written, chunk rows exist.
  def test_serve_door_greps_chunks_constructed_inline_no_worker
    lines = (1..30).map { |i| "door line #{i}: filler" }
    lines[14] = "door line 15: the Brinson passage lives here"
    snapshot = lines.join("\n") + "\n"
    source = mint_source(snapshot: snapshot) # C2 — staged, NO chunk rows

    text = execute_tool(@tool, src: "C2", pattern: "Brinson")
    assert_includes text, "the Brinson passage lives here",
                    "grep SERVES the matching chunk window (constructed inline)"
    assert_includes text, "chunk ", "the window renders as a chunk parcel"
    refute_empty conn[:chunks].where(source_id: source[:id], user_id: @user_id).to_a,
                 "the chunk rows exist after the serve"
    refute_empty conn[:serve_receipts].where(user_id: @user_id, source_id: source[:id]).to_a,
                 "receipts written"
  end

  # The borrowed class, reachable through the seam's rescue domain (I07):
  # ONE frozen copy lives in source_read's fixture — the seam raises
  # source_read's unchunked-source line verbatim (the unknown-source borrow
  # precedent).
  def test_unchunked_source_is_borrowed_from_source_read
    mint_source(snapshot: "no chunk rows for this one\n") # C2
    source = Kquest::Queries.resolve_source(conn, user_id: @user_id, quest_id: @quest_id, ref: "C2")
    without_chunk_strategies do
      produced = assert_raises(Kquest::Engine::Error) do
        execute_tool(@tool, src: "C2", pattern: "x")
      end
      assert_equal Kquest::Tools::Texts.refusal("source_read", "unchunked-source", src: source[:urn]),
                   produced.message, "the borrowed line, byte-identical"
      assert_equal Kquest::Tools::Texts.error_class("source_read", "unchunked-source"),
                   produced.error_class
    end
    error = assert_raises(KeyError) do
      Kquest::Tools::Texts.refusal("source_grep", "unchunked-source")
    end
    assert_includes error.message, "no frozen refusal class",
                    "no second frozen copy exists"
  end
end

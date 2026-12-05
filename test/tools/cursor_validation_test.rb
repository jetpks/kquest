# frozen_string_literal: true

require_relative "../support/tool_rig"
require "kernel/sync"

# The ONE cursor law (BACKLOG H3 / I14 G1): every row of the 0708Z audit
# table as a byte-matched test — the live incident shape refuses LOUDLY
# with the frozen invalid-cursor line (ONE copy in list.md; search and
# source_list borrow it), never a raw engine error, never a silent first
# page, never the empty-listing lie.
class CursorValidationTest < Minitest::Test
  include ToolRig

  TAKES = Kquest::Tools::Base::CURSOR_TAKES

  def setup
    mint
    @source = mint_source(snapshot: "cursor rig snapshot text\n")
    @list = build_tool("list")
    @search = build_tool("search")
    @source_list = build_tool("source_list")
  end

  def mint_claim_rows(n)
    n.times do |i|
      PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                          seq: i + 1, text: "claim text #{i}")
    end
  end

  def mint_evidence_row(reading:, created_at:, byte_start: 0, byte_end: 10)
    conn[:evidence].insert(
      user_id: @user_id, quest_id: @quest_id, source_id: @source[:id],
      snapshot_byte_count: @source[:text].bytesize, byte_start: byte_start,
      byte_end: byte_end, reading: reading, created_at: created_at
    )
  end

  # A staged-corpus row WITHOUT the blob upload — source_list and the
  # C0 refusals read ROWS only (the snapshot bytes are never served
  # here). (added_at, source_id) ordering is pinned by the staggered
  # added_at, the source_index order law.
  def mint_staged_row(i)
    urn = "kb:src:#{Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("row #{i}"))[0, 10]}"
    sid = conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{urn}",
      canonical_url: "https://example.test/#{urn}", urn: urn,
      title: "staged row #{i}", role: "citable", fetched_at: Time.now,
      snapshot_sha256: Digest::SHA256.hexdigest("snapshot #{i}"),
      raw_sha256: Digest::SHA256.hexdigest("raw #{i}"), snapshot_byte_count: 10
    )
    conn[:quest_sources].insert(quest_id: @quest_id, source_id: sid, user_id: @user_id,
                                added_at: Time.now - 3_600 + i)
    sid
  end

  def harness_invoke(tool, **args)
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                              config: Kquest::Engine.config(conn))
    Sync { harness.invoke(tool, audit_name: tool.class.tool_name, **args) }
  end

  # (1) a cross-listing letter refuses — the K listing's cursor must be
  # K-shaped; "E5" on the claim path never silently re-pages from the start.
  def test_claim_path_refuses_a_cross_listing_cursor
    mint_claim_rows(3)
    assert_refusal("list", "invalid-cursor",
                   slots: {cursor: "E5", takes: TAKES.fetch("K")},
                   planted: ["E5", "K-cursors (K1, K2", "does not address a row"]) do
      execute_tool(@list, label: "claim", after: "E5")
    end
  end

  # (2) THE LIVE INCIDENT: a K-cursor on the evidence listing reached
  # Sequel's offset guard raw on 2026-11-30 — now the frozen line, with
  # the E takes.
  def test_evidence_path_refuses_the_live_k_cursor
    mint_evidence_row(reading: "the fixture reading", created_at: Time.now - 60)
    assert_refusal("list", "invalid-cursor",
                   slots: {cursor: "K50", takes: TAKES.fetch("E")},
                   planted: ["K50", "E-cursors (E1, E2"]) do
      execute_tool(@list, label: "evidence", after: "K50")
    end
  end

  # (3) zero and zero-padded ordinals address no issued row.
  def test_zero_and_zero_padded_ordinals_refuse
    mint_claim_rows(2)
    mint_evidence_row(reading: "the fixture reading", created_at: Time.now - 60)
    [["K0", "claim", "K"], ["K00", "claim", "K"]].each do |cursor, label, prefix|
      assert_refusal("list", "invalid-cursor",
                     slots: {cursor: cursor, takes: TAKES.fetch(prefix)},
                     planted: [cursor]) do
        execute_tool(@list, label: label, after: cursor)
      end
    end
    assert_refusal("list", "invalid-cursor",
                   slots: {cursor: "E0", takes: TAKES.fetch("E")},
                   planted: ["E0"]) do
      execute_tool(@list, label: "evidence", after: "E0")
    end
  end

  # (4) a bare ordinal — String or Integer — is not a cursor at all.
  def test_bare_ordinal_and_integer_cursors_refuse
    mint_claim_rows(2)
    ["50", 50].each do |cursor|
      assert_refusal("list", "invalid-cursor",
                     slots: {cursor: "50", takes: TAKES.fetch("K")},
                     planted: ["50"]) do
        execute_tool(@list, label: "claim", after: cursor)
      end
    end
  end

  # (5a) a well-formed K-cursor past the quest's last claim is the SAME
  # refusal — never the `no claim nodes yet` empty answer (issued-range law).
  def test_out_of_range_k_cursor_refuses_never_the_empty_lie
    mint_claim_rows(2)
    produced = assert_refusal("list", "invalid-cursor",
                              slots: {cursor: "K999", takes: TAKES.fetch("K")},
                              planted: ["K999"]) do
      execute_tool(@list, label: "claim", after: "K999")
    end
    refute_includes produced.message, "no claim nodes yet"
  end

  # (5b) E999 is an IN-BAND refusal as Kquest::Engine::Error — the
  # `raise ArgumentError, "unknown after cursor"` terminal arm is dead.
  def test_out_of_range_e_cursor_refuses_in_band_never_argument_error
    mint_evidence_row(reading: "the fixture reading", created_at: Time.now - 60)
    produced = assert_raises(Kquest::Engine::Error) do
      execute_tool(@list, label: "evidence", after: "E999")
    end
    assert_equal Kquest::Tools::Texts.refusal("list", "invalid-cursor",
                                              cursor: "E999", takes: TAKES.fetch("E")),
                 produced.message
    assert_equal "INVALID-CURSOR", produced.error_class
  end

  # (6) search borrows the ONE line on BOTH paths; no second copy exists
  # in its fixture (the registry raises loudly on the borrow).
  def test_search_borrows_the_one_cursor_line
    mint_claim_rows(2)
    mint_evidence_row(reading: "the fixture reading", created_at: Time.now - 60)
    assert_refusal("list", "invalid-cursor",
                   slots: {cursor: "E5", takes: TAKES.fetch("K")},
                   planted: ["E5"]) do
      execute_tool(@search, text: "claim text", label: "claim", after: "E5")
    end
    assert_refusal("list", "invalid-cursor",
                   slots: {cursor: "K5", takes: TAKES.fetch("E")},
                   planted: ["K5"]) do
      execute_tool(@search, text: "fixture", label: "evidence", after: "K5")
    end
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("search", "invalid-cursor") }
  end

  # (7a) source_list refuses a foreign letter, a zero ordinal, a negative
  # ordinal, and an out-of-range staging ordinal — always teaching the C
  # vocabulary (the letter names the LISTING), never the tail, never
  # `no sources staged`.
  def test_source_list_refuses_foreign_and_bad_cursors
    mint_staged_row(1)
    ["K50", "C0", "C-1", "C999"].each do |cursor|
      produced = assert_refusal("list", "invalid-cursor",
                                slots: {cursor: cursor, takes: TAKES.fetch("C")},
                                planted: [cursor]) do
        execute_tool(@source_list, after: cursor)
      end
      refute_includes produced.message, "no sources staged"
    end
  end

  # (7b) the staging cursor still RESUMES: C50 past 50 staged rows opens
  # at C51.
  def test_source_list_c50_still_resumes_at_c51
    50.times { |i| mint_staged_row(i + 1) }
    lines = execute_tool(@source_list, after: "C50").split("\n")
    assert lines.first.start_with?("C51"), "the C50 cursor resumes at C51: #{lines.first}"
  end

  # (7c) the source_list borrow pin: no second copy in its fixture.
  def test_source_list_borrows_the_line_no_second_copy
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("source_list", "invalid-cursor") }
  end

  # (8a) the C0 hole is closed at the seam: resolve_source returns nil.
  def test_resolve_source_c0_and_c00_return_nil
    assert_nil Kquest::Queries.resolve_source(conn, user_id: @user_id, quest_id: @quest_id,
                                                     ref: "C0")
    assert_nil Kquest::Queries.resolve_source(conn, user_id: @user_id, quest_id: @quest_id,
                                                     ref: "C00")
  end

  # (8b) every caller's existing UNKNOWN-SOURCE refusal fires for C0 —
  # source_read and source_grep own copies, evidence_add borrows
  # source_read's (the write tool is untouched; nothing is written).
  def test_c0_refuses_through_all_three_callers
    assert_refusal("source_read", "unknown-source", slots: {src: "C0"}, planted: ["C0"]) do
      execute_tool(build_tool("source_read"), src: "C0")
    end
    assert_refusal("source_grep", "unknown-source", slots: {src: "C0"}, planted: ["C0"]) do
      execute_tool(build_tool("source_grep"), src: "C0", pattern: "x")
    end
    assert_refusal("source_read", "unknown-source", slots: {src: "C0"}, planted: ["C0"]) do
      execute_tool(build_tool("evidence_add"), src: "C0", byte_start: 0, byte_end: 5,
                                            reading: "a reading")
    end
    assert_empty conn[:evidence].where(user_id: @user_id).to_a,
                 "evidence_add's C0 refusal writes nothing"
  end

  # (9) the ordinal resolver's guard: below 1 (and any non-Integer)
  # returns nil — Sequel's offset guard is unreachable from any caller.
  def test_evidence_by_ordinal_guards_below_one
    mint_evidence_row(reading: "the fixture reading", created_at: Time.now - 60)
    tool = build_tool("list")
    assert_nil tool.send(:evidence_by_ordinal, 0)
    assert_nil tool.send(:evidence_by_ordinal, -1)
    assert_nil tool.send(:evidence_by_ordinal, nil)
    assert_nil tool.send(:evidence_by_ordinal, "3")
    refute_nil tool.send(:evidence_by_ordinal, 1)
  end

  # (10) through the REAL harness the refusals land in-band with the
  # audit row carrying the WORD-CLASS error_class — never a raw :: class.
  def test_real_harness_audits_the_cursor_refusal
    mint_evidence_row(reading: "the fixture reading", created_at: Time.now - 60)
    mint_claim_rows(2)
    outcome = harness_invoke(@list, label: "evidence", after: "K50")
    assert_equal Kquest::Tools::Texts.refusal("list", "invalid-cursor",
                                              cursor: "K50", takes: TAKES.fetch("E")),
                 outcome[:error]
    audit = conn[:tool_calls].where(session_id: @session[:id], tool: "list").order(:seq).last
    refute audit[:ok], "the refusal audits as not-ok"
    assert_equal "INVALID-CURSOR", audit[:error_class]
    refute_includes audit[:error_class], "::"

    outcome = harness_invoke(@list, label: "claim", after: "K0")
    assert_equal Kquest::Tools::Texts.refusal("list", "invalid-cursor",
                                              cursor: "K0", takes: TAKES.fetch("K")),
                 outcome[:error]
    audit = conn[:tool_calls].where(session_id: @session[:id], tool: "list").order(:seq).last
    assert_equal "INVALID-CURSOR", audit[:error_class]
    refute_includes audit[:error_class], "::"
  end

  # (11) a legal evidence cursor still resumes: E1 opens at E2. Two
  # DISJOINT ranges on one source (the range-unique + bounded constraints).
  def test_evidence_continuation_resumes_at_e2
    mint_evidence_row(reading: "first reading", created_at: Time.now - 120, byte_start: 0,
                      byte_end: 10)
    mint_evidence_row(reading: "second reading", created_at: Time.now - 60, byte_start: 12,
                      byte_end: 22)
    lines = execute_tool(@list, label: "evidence", after: "E1").split("\n")
    assert lines.first.start_with?("E2 "), "E1 resumes at E2: #{lines.first}"
  end
end

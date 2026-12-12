# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"
require "stringio"

# report_bind — the mechanical binding gate (I02 §9 + I61 `section-drafts`):
# the unbound DELIVERABLES bind in outline order, the version is MINTED at
# the bind, the citation index/ordinals/binding rows/footnote block/hash
# scan/standing flip ride ONE transaction; same inputs = byte-equal output.
class ReportBindTest < Minitest::Test
  include ToolRig

  FIXTURE = File.expand_path("../../lib/kquest/tools/fixtures/report_bind.md", __dir__)

  def setup
    mint
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    @tool = build_tool("report_draft")
    # The outline the address resolves against (chapter 1; a filed question
    # → section 1.1) — I61 §G5: the helper drafts by ADDRESS.
    chapter = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id,
                                     position: 1, title: "the scope")
    conn[:frontier_entries].insert(
      user_id: @user_id, quest_id: @quest_id, need: "the filed question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: chapter,
      chapter_set_by: "model"
    )
  end

  def draft_with_body(body)
    execute_tool(@tool, section: "1.1", deliverable: body)
    conn[:section_drafts].where(quest_id: @quest_id).first
  end

  # I65 §S2.5 §G6 re-aim — the bind's set is the ACCEPTED set only: the
  # drafted deliverable plants an ACCEPT first (a direct accepted_at plant —
  # the section_review accept arm's own write, R6), so the bind scans the
  # SAME deliverable and refuses/binds with the landed strength.
  def accept_the_draft
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
  end

  def test_bind_flips_standing_and_binds_ordinals
    draft_with_body("cites the first staged source[^1] and the second[^2].")
    accept_the_draft # I65 §G6 re-aim: the accepted set is what binds
    s1 = mint_source(snapshot: "a", title: "First", added_at: Time.now - 60)
    s2 = mint_source(snapshot: "b", title: "Second", added_at: Time.now - 30)

    bind = build_tool("report_bind")
    answer = execute_tool(bind)

    version = conn[:report_versions].where(quest_id: @quest_id).first
    assert version[:standing]
    refute_nil version[:bound_at]
    citations = conn[:report_citations].where(report_version_id: version[:id]).to_a
    assert_equal [1, 2], citations.map { |c| c[:ordinal] }.sort
    assert_equal s1[:id], citations.find { |c| c[:ordinal] == 1 }[:source_id]
    assert_match(/\Areport_bind: version 1 bound — citations=2 ordinals dense footnote block rendered standing=true — sections=1 bound of 2 in the outline; unplaced drafts not bound: 0\z/,
                 answer)
    assert_equal version[:id],
                 conn[:section_drafts].where(quest_id: @quest_id).first[:bound_version_id],
                 "the bound version is set on exactly the bound rows"
  end

  def test_binding_determinism_byte_equal
    body = "cites the first staged source[^1]."
    draft_with_body(body)
    accept_the_draft # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", title: "Deterministic", added_at: Time.now - 60)
    execute_tool(build_tool("report_bind"))

    # re-running the PASS over the same body + corpus is byte-equal
    # (uq_report_citations_ordinal keeps the ROWS unique; the RENDER is pure)
    version = conn[:report_versions].where(quest_id: @quest_id).first
    binder = Kquest::Queries::ReportBinding.new(conn: conn)
    first = binder.bind(user_id: @user_id, quest_id: @quest_id, version_row: version, body: body)
    second = binder.bind(user_id: @user_id, quest_id: @quest_id, version_row: version, body: body)
    assert_equal first[:footnote_block], second[:footnote_block]
    assert_equal first[:citations].map(&:to_h), second[:citations].map(&:to_h)
  end

  def test_ordinal_unbound_refusal_byte_matched
    draft_with_body("cites beyond the corpus[^3].")
    accept_the_draft # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", added_at: Time.now - 60)

    # I23 (I02 DR-19 / I05 DR-15): the refusals carry the PLACE — the
    # %{section} slot's value names the section by ADDRESS + title (I61 R8:
    # `in section 1.1 "<title>"`, never a heading scan).
    assert_refusal("report_bind", "ordinal-unbound",
                   slots: {ordinal: "[^3]", section: 'in section 1.1 "the filed question"',
                           corpus: "holds 1 sources (ordinals 1..1)", imports: "holds 0 more"},
                   planted: ["[^3]", "1 sources", "first appears in section 1.1"]) do
      execute_tool(build_tool("report_bind"))
    end
  end

  def test_import_unmarked_refusal_byte_matched
    draft_with_body("cites out of corpus[^2].")
    accept_the_draft # I65 §G6 re-aim: the accepted set is what binds
    mint_source(snapshot: "a", added_at: Time.now - 60)
    # the cited ordinal exists in the user's tenancy but OUTSIDE this quest's
    # corpus — the manifest is the only legal route (never silent)
    require "digest"
    other_quest = conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "another fixture quest",
                                       web_call_budget: 1, token_budget: 1, spend_budget_usd: 1.0)
    urn = "kb:src:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    sha = Digest::SHA256.hexdigest("b")
    source_id = conn[:sources].insert(
      user_id: @user_id, url: "https://example.test/#{urn}", canonical_url: "https://example.test/#{urn}",
      urn: urn, title: "Out-of-corpus source", role: "citable", fetched_at: Time.now,
      snapshot_sha256: sha, raw_sha256: sha, snapshot_byte_count: 1
    )
    conn[:quest_sources].insert(quest_id: other_quest, source_id: source_id, user_id: @user_id)

    # I23 (I02 DR-19 / I05 DR-15): the located %{section} value names the place.
    assert_refusal("report_bind", "import-unmarked",
                   slots: {ordinal: "[^2]", section: 'in section 1.1 "the filed question"'},
                   planted: ["[^2]", "first appears in section 1.1"]) do
      execute_tool(build_tool("report_bind"))
    end
  end

  def test_hash_transcription_refusal_byte_matched
    draft_with_body("the body transcribes a hash kb:src:AAAAAAAAA1 inline")
    accept_the_draft # I65 §G6 re-aim: the accepted set is what binds

    assert_refusal("report_bind", "hash-transcription", slots: {}, planted: []) do
      execute_tool(build_tool("report_bind"))
    end
  end
end

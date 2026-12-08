# frozen_string_literal: true

require_relative "../support/tool_rig"

# A STANCE WITHOUT A PARENT IS REFUSED AND TAUGHT (I49 `contracted-outline`,
# closing I48's F-1; BRIEF §3; note-20261207T0018Z §2.5; §S7; AC7).
#
# `expansion=` names how a question stands to a PARENT question — a stance
# describes an EDGE — so it is refused without `parent=`. Before this
# iteration the argument was silently DROPPED at the insert: the call
# succeeded, the row landed with `parent_id`/`expansion_kind`/
# `expansion_reason` all NULL, and nothing was taught (the tool's own comment
# claimed the DDL taught the shape in-band; it never reached the insert).
#
# The refusal ORDER is frozen (§S7.2) and tested on the two shapes that could
# agree either way: a BOGUS stance with no parent is `expansion-without-parent`
# (the missing parent is the fault that matters), a bogus stance WITH a parent
# is `expansion-unknown`. `reason=` without `parent=` stays legal — it is the
# FILING's audit trail.
class FrontierAddStanceTest < Minitest::Test
  include ToolRig

  def setup
    mint
    # I50 `proposal-unit` (§S4.1's door table): a ROOT-LEVEL filing beside a
    # chapter is the OPERATOR's own hand now — the agent proposes
    # (`propose chapter_position=`) and the operator disposes. This file tests
    # the FILING's shape, so it drives the door whose session that shape is
    # legal in; the agent-side refusal is `frontier_add_proposal_test.rb`'s.
    @session[:driver] = "operator"
    @chapter_id = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                         title: "the chapter whose answer hinges on it",
                                         state: "active", source: "test")
    @claim_id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                            seq: 1, text: "the claim the question is about")
    @tool = build_tool("frontier_add")
  end

  def rows = conn[:frontier_entries].where(quest_id: @quest_id).count
  def audit_rows = conn[:tool_calls].where(user_id: @user_id).count

  # The frozen line, read back through the loader — never copied into this
  # test (the fixture is the byte source of record).
  def assert_stance_refusal(got)
    before = rows
    before_audit = audit_rows
    assert_refusal("frontier_add", "expansion-without-parent",
                   slots: {got: got}, planted: [got]) do
      yield
    end
    assert_equal before, rows, "the refused pose writes NOTHING"
    assert_equal before_audit, audit_rows, "and no audit row records a mutation"
  end

  # Every anchor shape: a claim, a chapter, or none (which is `no-anchor`, the
  # earlier class — a call that names no anchor is not a pose at all).
  def test_a_stance_with_a_claim_and_no_parent_is_refused
    assert_stance_refusal("refinement") do
      execute_tool(@tool, claim: "K1", expansion: "refinement", reason: "the one-line why",
                    need: "a question about a claim, with a stance and no parent",
                    uncertainty: 3, relevance: 3)
    end
  end

  # I56 §S7.2: the chapter filing (chapter_position=) is an EDGE now — a
  # stance rides it, with `reason=` required. The claim-anchored pose (no
  # parent, no chapter) is the map root and stays refused.
  def test_a_stance_with_a_chapter_filing_records_the_triple
    answer = execute_tool(@tool, chapter_position: 1, expansion: "aspect",
                          reason: "the one-line why",
                          need: "a question filed beside a chapter, with a stance",
                          uncertainty: 3, relevance: 3)
    entry = conn[:frontier_entries].where(quest_id: @quest_id,
                                          need: "a question filed beside a chapter, with a stance")
                                   .first
    refute_nil entry, "the pose lands"
    assert_equal "aspect", entry[:expansion_kind], "the stance rides the filing"
    assert_equal "operator", entry[:expansion_set_by],
                 "the setter is the session's driver (§S7.2c)"
    assert_equal "the one-line why", entry[:expansion_reason]
    assert_equal "model", entry[:chapter_set_by], "the filing literal is landed and unmoved"
    assert_includes answer, "frontier entry opened", "the pose answers with the opened row"
  end

  def test_a_stance_with_no_anchor_at_all_is_still_no_anchor
    before = rows
    assert_refusal("frontier_add", "no-anchor",
                   slots: {aliases: "claim=<K-alias>, parent=<Q-alias>, chapter_position=<N>"},
                   planted: ["parent=<Q-alias>"]) do
      execute_tool(@tool, expansion: "rival", reason: "the one-line why",
                    need: "a question anchored to nothing but a stance",
                    uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows, "nothing is written"
  end

  # The frozen order (§S7.2), on the shape that could agree either way: a
  # BOGUS stance on the MAP-ROOT pose is `expansion-without-parent` (the
  # missing edge is the fault that matters), never `expansion-unknown`.
  def test_a_bogus_stance_without_an_edge_is_the_new_class_not_expansion_unknown
    assert_stance_refusal("variation") do
      execute_tool(@tool, claim: "K1", expansion: "variation", reason: "why",
                    need: "a bogus stance on the map root", uncertainty: 3, relevance: 3)
    end
  end

  def test_a_bogus_stance_with_a_parent_is_expansion_unknown
    execute_tool(@tool, chapter_position: 1, need: "the parent question",
                  uncertainty: 3, relevance: 3)
    parent_seq = conn[:v_question].where(quest_id: @quest_id,
                                        need: "the parent question").get(:question_seq)
    before = rows
    assert_refusal("frontier_add", "expansion-unknown",
                   slots: {got: "variation", takes: "aspect | refinement | rival"},
                   planted: ["variation"]) do
      execute_tool(@tool, parent: "Q#{parent_seq}", expansion: "variation", reason: "why",
                    need: "a bogus stance with a parent", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows
  end

  # The anchor errors that are NOT this class keep their own place in the
  # order: a bogus claim is `unknown-node` even when a stance is named, and an
  # unknown parent is `unknown-question`.
  def test_the_earlier_anchors_still_come_first
    before = rows
    assert_refusal("frontier_add", "unknown-node",
                   slots: {id: "K99"}, planted: ["K99"]) do
      execute_tool(@tool, claim: "K99", expansion: "aspect", reason: "why",
                    need: "an unknown claim with a stance", uncertainty: 3, relevance: 3)
    end
    assert_refusal("frontier_add", "unknown-question",
                   slots: {id: "Q42"}, planted: ["Q42"]) do
      execute_tool(@tool, parent: "Q42", expansion: "aspect", reason: "why",
                    need: "an unknown parent with a stance", uncertainty: 3, relevance: 3)
    end
    assert_equal before, rows, "neither refusal wrote anything"
  end

  def test_the_scores_still_come_before_the_stance
    before = rows
    assert_refusal("frontier_add", "score-range", slots: {}) do
      execute_tool(@tool, chapter_position: 1, expansion: "refinement", reason: "why",
                    need: "a stance with bad scores", uncertainty: 9, relevance: 3)
    end
    assert_equal before, rows
  end

  # `reason=` WITHOUT `parent=` is still the FILING's audit trail — no other
  # argument's absence becomes an error (the landed law this iteration must
  # not break).
  def test_a_reason_without_a_parent_is_still_the_filings_audit_trail
    answer = execute_tool(@tool, chapter_position: 1, reason: "the chapter's answer hinges on it",
                          need: "a question filed beside a chapter", uncertainty: 3, relevance: 3)
    entry = conn[:frontier_entries].where(quest_id: @quest_id,
                                          need: "a question filed beside a chapter").first
    refute_nil entry, "the pose lands"
    assert_equal "the chapter's answer hinges on it", entry[:chapter_reason],
                 "reason= is the filing's audit trail when no parent is named"
    assert_nil entry[:parent_id]
    assert_nil entry[:expansion_kind], "and no stance is invented"
    assert_includes answer, "root, beside ch.1"
  end

  # The census reads the new class (and the counts move 99 → 100 elsewhere:
  # `script/readme_census.sh --check` is the gate's arm).
  def test_the_refusal_is_in_the_frozen_census
    assert_includes Kquest::Tools::Texts.refusal_classes("frontier_add"),
                    "expansion-without-parent"
    assert_equal "EXPANSION-WITHOUT-PARENT",
                 Kquest::Tools::Texts.error_class("frontier_add", "expansion-without-parent")
    line = Kquest::Tools::Texts.refusal("frontier_add", "expansion-without-parent",
                                        got: "refinement")
    assert_includes line, "expansion=refinement", "the caller's own argument is located"
    refute_includes line, "%{", "no slot is left unrendered"
  end

  # The overclaim is gone (§S7.3): the tool names the refusal it raises, and
  # no longer claims the DDL teaches the shape in-band.
  def test_the_tool_names_the_refusal_it_raises
    source = File.read(File.expand_path("../../lib/kquest/tools/frontier_add.rb", __dir__))
    assert_includes source, "\"expansion-without-parent\"",
                    "the tool's arm names the frozen class"
    refute_includes source, "taught in-band",
                    "the old overclaim (the DDL teaches the shape) is gone"
    assert_includes source, "ck_frontier_expansion_provenance",
                    "the DDL is still named — as the row-level BACKSTOP"
    fixture = File.read(File.expand_path("../../lib/kquest/tools/fixtures/frontier_add.md", __dir__))
    assert_includes fixture,
                    "`expansion=` names the edge's stance and rides BOTH edge shapes",
                    "the fixture's header carries the amended sentence (§S7.4)"
  end
end

Minitest.after_run { puts "FRONTIER_ADD_STANCE_OK" }

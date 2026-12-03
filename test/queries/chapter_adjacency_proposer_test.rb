# frozen_string_literal: true

require_relative "../tools/texts_test"
require_relative "../../lib/kquest/queries/chapter_adjacency_proposer"

# ChapterAdjacencyProposer — triage as a PROPOSAL (stage 1 step (4), the
# operator's 2026-12-02 ruling: delegate the judgment to the model, review
# it). The completion is injected; these tests pin the parsing, the
# rejection of unknown chapters/entries, the missing-entry default, the
# halving fallback for an unparseable chunk, and apply!'s provenance and its
# hands-off rule for operator filings.
class ChapterAdjacencyProposerTest < Minitest::Test
  include ToolRig

  def setup
    mint
    @c1, @c2 = [1, 2].map do |pos|
      conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: pos,
                             title: "chapter #{pos}", intent: "the question #{pos}", state: "active", source: "test")
      conn[:chapters].where(quest_id: @quest_id, position: pos).first[:id]
    end
  end

  def need(seq, text = nil, mass: 4)
    claim = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq,
                                        text: text || "claim for need #{seq}")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim,
                                   need: "need #{seq} #{rand(1_000_000)}", uncertainty: mass / 2, relevance: 2,
                                   state: "open", spawned_by_phase_id: @session[:phase_id])
    conn[:frontier_entries].where(quest_id: @quest_id, claim_id: claim).first[:id]
  end

  def needs(n) = (1..n).map { |i| need(i) }

  def row(entry_id, chapter, reason = "because")
    {entry_id: entry_id, chapter: chapter, reason: reason}
  end

  def proposer(responses)
    calls = []
    complete = lambda do |instructions:, prompt:|
      calls << prompt
      r = responses.shift
      r.respond_to?(:call) ? r.call : r
    end
    [Kquest::Queries::ChapterAdjacencyProposer.new(conn: conn, complete: complete), calls]
  end

  def test_parses_a_json_array_and_maps_positions_to_chapters
    e1, e2 = needs(2)
    p, = proposer([JSON.generate([row(e1, 2, "ch. 2 hinges"), row(e2, nil, "strengthens only")])])
    out = p.proposals(quest_id: @quest_id)
    assert_equal [{entry_id: e1, chapter_position: 2, chapter_id: @c2, reason: "ch. 2 hinges"},
                  {entry_id: e2, chapter_position: nil, chapter_id: nil, reason: "strengthens only"}], out
  end

  def test_tolerates_a_fenced_block_and_a_chapter_named_by_string
    e1, = needs(1)
    fenced = "```json\n#{JSON.generate([row(e1, "2", "x")])}\n```"
    p, = proposer([fenced])
    assert_equal @c2, p.proposals(quest_id: @quest_id).first[:chapter_id]
  end

  def test_rejects_unknown_chapters_and_entries_and_defaults_missing_ones
    e1, e2 = needs(2)
    payload = [row(e1, 9, "no such chapter"), row("00000000-0000-0000-0000-000000000000", 1, "ghost")]
    p, = proposer([JSON.generate(payload)])
    out = p.proposals(quest_id: @quest_id)
    assert_equal [e1, e2].sort, out.map { |r| r[:entry_id] }.sort, "every need gets a row"
    assert out.all? { |r| r[:chapter_id].nil? }
    assert_equal "no proposal", out.find { |r| r[:entry_id] == e1 }[:reason], "a rejected chapter reads as no proposal"
    assert_equal [[e1, :unknown_chapter], ["00000000-0000-0000-0000-000000000000", :unknown_entry]], p.last_rejected
  end

  def test_an_unparseable_chunk_is_halved_until_it_parses
    needs(4)
    p, = proposer([])
    ids = p.open_needs(quest_id: @quest_id).map { |n| n[:entry_id] }.sort # the chunk order is mass desc, entry_id
    good = ->(slice) { JSON.generate(slice.map { |id| row(id, 1, "hinges") }) }
    # chunk 1 (all 4) → a TRUNCATED array (has '[', never closes); halves (2 + 2) → good each
    responses = ['[{"entry_id": "' + ids[0].to_s + '", "chapter": ',
                 -> { good.call(ids[0, 2]) },
                 -> { good.call(ids[2, 2]) }]
    p, = proposer(responses)
    splits = 0
    p.on_split = ->(_size) { splits += 1 }
    out = p.proposals(quest_id: @quest_id)
    assert_equal 4, out.size
    assert out.all? { |r| r[:chapter_id] == @c1 }
    assert_equal 1, splits
  end

  def test_a_single_need_whose_array_never_parses_is_recorded_not_raised
    e1, = needs(1)
    p, = proposer(['[{"entry_id": "', '[{ "chapter": }]'])
    out = p.proposals(quest_id: @quest_id)
    assert_equal 1, out.size
    assert_nil out.first[:chapter_id]
    assert_match(/no parseable output/, out.first[:reason])
    assert_equal [[e1, :unparseable]], p.last_rejected
  end

  # The 2026-12-02 lesson: a model that decides "none" answers in PROSE. That
  # is a verdict for the whole slice, not a parse failure — it must not halve
  # (a silent halving cascade looked like runaway thinking until
  # sig_generation_stops showed zero 'length' stops).
  def test_a_prose_none_reply_is_a_verdict_not_a_halving
    e1, e2 = needs(2)
    p, calls = proposer(["None of these bear on any chapter; they stay filed."])
    splits = 0
    p.on_split = ->(_n) { splits += 1 }
    out = p.proposals(quest_id: @quest_id)
    assert_equal 1, calls.size, "one call, no cascade"
    assert_equal 0, splits
    assert_equal [e1, e2].sort, out.map { |r| r[:entry_id] }.sort
    assert out.all? { |r| r[:chapter_id].nil? && r[:reason] == "no proposal" }
    assert_equal [[e1, :none_named], [e2, :none_named]].sort, p.last_rejected.sort
  end

  def test_an_array_wrapped_in_an_object_or_followed_by_prose_parses
    e1, = needs(1)
    p, = proposer(['Sure! {"links": ' + JSON.generate([row(e1, 1, "hinges")]) + "} hope that helps"])
    assert_equal @c1, p.proposals(quest_id: @quest_id).first[:chapter_id]
  end

  def test_apply_writes_model_filings_with_their_reason_and_clears_when_filed
    e1, e2 = needs(2)
    p, = proposer([JSON.generate([row(e1, 2, "ch. 2 hinges"), row(e2, nil, "strengthens only")])])
    n = p.apply!(quest_id: @quest_id, proposals: p.proposals(quest_id: @quest_id))
    assert_equal 2, n
    a = conn[:frontier_entries].where(id: e1).first
    assert_equal @c2, a[:chapter_id]
    assert_equal "model", a[:chapter_set_by]
    assert_equal "ch. 2 hinges", a[:chapter_reason]
    b = conn[:frontier_entries].where(id: e2).first
    assert_nil b[:chapter_id]
    assert_nil b[:chapter_set_by]
    assert_nil b[:chapter_reason]
  end

  def test_apply_leaves_operator_filings_alone_unless_overwrite
    e1, e2 = needs(2)
    conn[:frontier_entries].where(id: e1).update(chapter_id: @c1, chapter_set_by: "operator")
    p, = proposer([JSON.generate([row(e1, 2, "model says 2"), row(e2, 1, "model says 1")])])
    proposals = p.proposals(quest_id: @quest_id)
    assert_equal 1, p.apply!(quest_id: @quest_id, proposals: proposals), "the operator's filing is skipped"
    assert_equal @c1, conn[:frontier_entries].where(id: e1).first[:chapter_id]
    assert_equal "operator", conn[:frontier_entries].where(id: e1).first[:chapter_set_by]
    assert_equal 2, p.apply!(quest_id: @quest_id, proposals: proposals, overwrite: true)
    assert_equal @c2, conn[:frontier_entries].where(id: e1).first[:chapter_id]
    assert_equal "model", conn[:frontier_entries].where(id: e1).first[:chapter_set_by]
  end

  def test_empty_quest_short_circuits_without_a_call
    p, calls = proposer([])
    assert_equal [], p.proposals(quest_id: @quest_id)
    assert_empty calls
  end

  def test_the_prompt_carries_the_skeleton_and_each_need_with_its_claim
    e1, = [need(1, "a claim about witnesses")]
    p, calls = proposer([JSON.generate([row(e1, nil, "x")])])
    p.proposals(quest_id: @quest_id)
    prompt = calls.first
    assert_includes prompt, "1. chapter 1"
    assert_includes prompt, "intent: the question 1"
    assert_includes prompt, "entry_id=#{e1}"
    assert_includes prompt, "a claim about witnesses"
  end
end

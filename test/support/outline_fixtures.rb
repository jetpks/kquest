# frozen_string_literal: true

require_relative "../test_helper"
require_relative "orchestrator_fixtures"
require_relative "pipeline_fixtures"
require_relative "../../lib/kquest/queries/contracted_outline"

# THE OUTLINE FIXTURE (I49 `contracted-outline`): one graph builder for the
# outline's proofs, so the three query files + the two-surface file pose the
# SAME shapes instead of copying them.
#
# Every question is minted with an EXPLICIT `opened_at` (`at:`), because the
# suite's transactional default stamps `now()` — the transaction-start time —
# on every row a test mints, so the tree's own order (`opened_at, id`, the
# rank behind `question_seq` and behind every address) would tie and fall back
# to a uuid. The neighbours' convention (`question_tree_test.rb`'s `at:`),
# stated once here (test/support/test_isolation.rb says why).
module OutlineFixtures
  # The tenancy the outline proofs share: user, quest, one phase to own the
  # questions, and the ONE reader.
  def outline_setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy.fetch(:user_id)
    @quest_id = @tenancy.fetch(:quest_id)
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle")
    @outline = Kquest::Queries::ContractedOutline.new(conn: conn)
  end

  def outline_teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  # The document under test.
  def outline(cap: Kquest::Queries::ContractedOutline::OUTLINE_CAP)
    @outline.call(quest_id: @quest_id, cap: cap)
  end

  def chapter(position:, title: "chapter #{position}", state: "active")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  # A question. `at:` is SECONDS relative to now (negative = older): the
  # sibling order, and therefore every address, is this number's order.
  def question(need:, at: 0, parent_id: nil, chapter_id: nil, state: "open", kind: "aspect",
               claim_id: nil)
    row = {user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: 3, relevance: 3,
           state: state, spawned_by_phase_id: @phase_id, opened_at: Time.now + at,
           parent_id: parent_id, claim_id: claim_id}
    if chapter_id
      row[:chapter_id] = chapter_id
      row[:chapter_set_by] = "model"
    end
    if parent_id
      row[:expansion_kind] = kind
      row[:expansion_set_by] = "model"
      row[:expansion_reason] = "the parent's answer turns on it"
    end
    if state == "closed"
      row[:closed_at] = Time.now
      row[:closure_type] = "internal"
    end
    conn[:frontier_entries].insert(row)
  end

  def claim(seq:, text: "claim #{seq}", terminal: nil)
    id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id,
                                     seq: seq, text: text)
    conn[:claims].where(id: id).update(terminal_type: terminal,
                                       terminal_basis: terminal && "the fixture's own basis")
    id
  end

  # A claim MINTED for a chapter (`claims.built_for_chapter_id`) — the
  # effective association's `built_for` arm while the claim is unlinked.
  def claim_built_for(chapter_id, seq:, text: "built for #{seq}")
    claim(seq: seq, text: text).tap do |id|
      conn[:claims].where(id: id).update(built_for_chapter_id: chapter_id)
    end
  end

  # A `chapter_claims` link — the association's `link` arm (and the reason a
  # linked `built_for` claim adds nothing new).
  def link(chapter_id, claim_id, role: "supporting")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: @quest_id,
                                 chapter_id: chapter_id, claim_id: claim_id, role: role)
  end

  def close_question(id)
    conn[:frontier_entries].where(id: id).update(state: "closed", closed_at: Time.now,
                                                 closure_type: "internal")
  end

  # The document as the two surfaces would JSON-encode it, for cross-shape
  # comparison (the props arrive parsed from the request stack).
  def outline_json(cap: Kquest::Queries::ContractedOutline::OUTLINE_CAP)
    JSON.parse(JSON.generate(outline(cap: cap)))
  end
end

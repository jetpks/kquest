# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../../lib/kquest/queries/corroborate_queue"
require_relative "../../lib/kquest/queries/settle_queue"

# The depth queue's ONE reader on fixtures (quest restructure stage 2, I20
# `corroborate`, ENTRY 3 — AC (4) "the depth queue on fixtures"):
# Kquest::Queries::CorroborateQueue owes a LINE when a claim under an
# ACTIVE chapter closes by derivation, is graded accumulation/synthesis,
# and its terminal leaves reach fewer than 2 CHANNELS — the
# independence-aware count (a derives-from / same-sphere pair is ONE
# channel; a cycle is one channel and the walk terminates; only `supports`
# edges reach sources; an unknown source stands apart). A restatement is
# never owed; an open derivation is not a line; a claim under a retired
# chapter owes nothing; another quest's rows owe nothing here. The
# settle_kind_schema_test chassis: OrchestratorFixtures tenancy, direct
# inserts, NO ToolRig. All keyless.
class CorroborateQueueTest < Minitest::Test
  SNAPSHOT = ("source bytes " * 256).freeze # 3584 bytes: every fixture range slices it

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @seq = 0
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def queue
    Kquest::Queries::CorroborateQueue.new(conn: conn)
  end

  def lines(quest_id: @quest_id)
    queue.lines(quest_id: quest_id)
  end

  # ── fixtures ──────────────────────────────────────────────────────────

  def other_quest
    @other_quest ||= OrchestratorFixtures.mint_quest(conn, user_id: @user_id,
                                                     topic: "the second question")
  end

  # Find-or-create: uq_chapters_quest_position (a chapter is shared by the
  # claims linked under it).
  def chapter(quest_id: @quest_id, position: 1, title: "the chapter", state: "active")
    existing = conn[:chapters].where(quest_id: quest_id, position: position).first
    return existing[:id] if existing

    conn[:chapters].insert(user_id: @user_id, quest_id: quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: quest_id, position: position).first[:id]
  end

  # Every claim text carries the running counter: uq_claims_quest_canonical.
  def claim(text, quest_id: @quest_id, terminal: nil)
    id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: quest_id,
                                     seq: (@seq += 1), text: "#{text} ##{@seq}")
    if terminal
      conn[:claims].where(id: id).update(terminal_type: terminal, terminal_basis: "fixture")
    end
    id
  end

  # A staged source with its typed independence field (K164: `set_by`
  # records who declared it — the fixture's is the model). A referencing
  # kind names its reference; the other kinds carry none.
  def source(quest_id: @quest_id, independence_kind: "unknown", independence_of: nil)
    minted = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: quest_id,
                                              snapshot: SNAPSHOT, title: "a fixture source")
    conn[:sources].where(id: minted[:id])
                   .update(independence_kind: independence_kind,
                           independence_of: independence_of,
                           independence_set_by: independence_of ? "model" : "unknown")
    minted.merge(quest_id: quest_id)
  end

  # A reading on a source wired to a claim: the evidence row (a fresh
  # byte range each time — uq_evidence_quest_range) + its edge (relation:
  # supports unless said).
  def anchor(claim_id, src, relation: "supports")
    start = (@range = (@range || 0) + 1) * 16
    evidence_id = conn[:evidence].insert(
      user_id: @user_id, quest_id: src[:quest_id], source_id: src[:id],
      reading: "a reading", byte_start: start, byte_end: start + 8,
      snapshot_byte_count: SNAPSHOT.bytesize
    )
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: src[:quest_id],
                                 evidence_id: evidence_id, relation: relation,
                                 claim_id: claim_id, position: 1)
    evidence_id
  end

  # One derivation row (every row of a claim carries the claim's kind).
  def derive(claim_id, parent_claim_id, position:, kind:, quest_id: @quest_id)
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: quest_id, claim_id: claim_id,
                                    parent_claim_id: parent_claim_id, position: position,
                                    kind: kind, kind_set_by: "model")
  end

  def link(claim_id, chapter_id, quest_id: @quest_id, role: "supporting")
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: quest_id, chapter_id: chapter_id,
                                 claim_id: claim_id, role: role)
  end

  # A closed derivation under a chapter: the root derives, as `kind`, from
  # one TYPED TERMINAL parent per entry of `sources`, each anchored to its
  # source through a supports edge (a `nil` entry: a typed terminal that
  # reaches no source). Returns the root's claim id.
  def plant_line(kind:, sources:, position: 1, quest_id: @quest_id, state: "active")
    root = claim("P: the #{kind} claim", quest_id: quest_id)
    sources.each_with_index do |src, i|
      parent = claim("parent of P", quest_id: quest_id, terminal: "primary-empirical")
      anchor(parent, src) if src
      derive(root, parent, position: i + 1, kind: kind, quest_id: quest_id)
    end
    link(root, chapter(quest_id: quest_id, position: position, state: state), quest_id: quest_id)
    root
  end

  def corroborate_phase(quest_id: @quest_id)
    @phase_ids ||= {}
    @phase_ids[quest_id] ||= conn[:phases].insert(user_id: @user_id, quest_id: quest_id,
                                                  kind: "corroborate", round_no: 1,
                                                  state: "pending")
  end

  # An open need FILED BESIDE a chapter — the settle side of the queue.
  def plant_need(position: 3, need: "an owed question", quest_id: @quest_id)
    need_claim = claim("a need's claim", quest_id: quest_id)
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: quest_id,
                                   claim_id: need_claim, need: need,
                                   uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: corroborate_phase(quest_id: quest_id),
                                   chapter_id: chapter(quest_id: quest_id, position: position),
                                   chapter_set_by: "operator")
    need_claim
  end

  # ── (a) one channel: a derivative copy adds nothing (K60) ────────────

  def test_an_accumulation_whose_second_source_derives_from_the_first_is_owed_as_one_channel
    first = source(independence_kind: "independent")
    copy = source(independence_kind: "derives-from", independence_of: first[:id])
    plant_line(kind: "accumulation", sources: [first, copy])

    owed = lines
    assert_equal 1, owed.size, "two sources, ONE channel → fewer than two → owed"
    row = owed.first
    assert_equal "accumulation", row.fetch(:kind)
    assert_equal 1, row.fetch(:channels)
    assert_equal 1, row.fetch(:position)
    assert_equal "the chapter", row.fetch(:title)
    assert_match(/\AP: the accumulation claim #\d+\z/, row.fetch(:text))
    assert_equal 1, queue.count(quest_id: @quest_id)
  end

  # ── (b) two channels: independent, unknown, and a mixed pair ─────────

  def test_two_independent_sources_are_two_channels_and_not_owed
    plant_line(kind: "accumulation", sources: [source(independence_kind: "independent"),
                                               source(independence_kind: "independent")])
    assert_empty lines
    assert_equal 0, queue.count(quest_id: @quest_id)
  end

  def test_two_undeclared_sources_are_two_channels_and_not_owed
    plant_line(kind: "accumulation", sources: [source, source])
    assert_empty lines, "unknown stands apart — independence is never collapsed by assumption"
  end

  def test_an_independent_and_an_undeclared_source_are_two_channels_and_not_owed
    plant_line(kind: "accumulation", sources: [source(independence_kind: "independent"), source])
    assert_empty lines
  end

  # ── (c) a restatement inherits — never owed ──────────────────────────

  def test_a_restatement_with_one_parent_reaching_one_source_is_never_owed
    plant_line(kind: "restatement", sources: [source(independence_kind: "independent")])
    assert_empty lines, "a restatement inherits its one parent's lines, whatever they are"
    assert_equal 0, queue.count(quest_id: @quest_id)
  end

  # ── (d) the K130 shape: five parents, one witness ────────────────────

  def test_a_synthesis_with_five_parents_reaching_one_source_is_owed
    one = source(independence_kind: "independent")
    plant_line(kind: "synthesis", sources: [one, one, one, one, one])
    owed = lines
    assert_equal 1, owed.size, "N copies carry the weight of one witness"
    assert_equal "synthesis", owed.first.fetch(:kind)
    assert_equal 1, owed.first.fetch(:channels)
  end

  # ── (e) a retired chapter's question is not being asked ──────────────

  def test_the_same_line_under_a_retired_chapter_owes_nothing
    first = source(independence_kind: "independent")
    copy = source(independence_kind: "derives-from", independence_of: first[:id])
    plant_line(kind: "accumulation", sources: [first, copy], state: "retired")
    assert_empty lines
    assert_equal 0, queue.count(quest_id: @quest_id)
  end

  # ── (f) same-sphere collapses like derives-from (K303) ───────────────

  def test_a_same_sphere_pair_collapses_into_one_channel
    first = source(independence_kind: "independent")
    sibling = source(independence_kind: "same-sphere", independence_of: first[:id])
    plant_line(kind: "accumulation", sources: [first, sibling])
    assert_equal 1, lines.size
    assert_equal 1, lines.first.fetch(:channels)
  end

  # ── (g) chains and cycles: the channel walk is transitive and safe ───

  def test_a_three_link_chain_is_one_channel_through_transitive_leaves
    c = source(independence_kind: "independent")
    b = source(independence_kind: "derives-from", independence_of: c[:id])
    a = source(independence_kind: "derives-from", independence_of: b[:id])
    # The leaves sit TWO derivations down: root → mid → typed terminal.
    root = claim("P: the accumulation claim")
    [a, c].each_with_index do |src, i|
      leaf = claim("the leaf", terminal: "primary-empirical")
      anchor(leaf, src)
      mid = claim("the mid claim")
      derive(mid, leaf, position: 1, kind: "restatement")
      derive(root, mid, position: i + 1, kind: "accumulation")
    end
    link(root, chapter)
    owed = lines
    assert_equal 1, owed.size, "A derives-from B derives-from C: three sources, ONE channel"
    assert_equal 1, owed.first.fetch(:channels)
  end

  def test_a_two_source_reference_cycle_is_one_channel_and_terminates
    a = source(independence_kind: "unknown")
    b = source(independence_kind: "derives-from", independence_of: a[:id])
    conn[:sources].where(id: a[:id])
                   .update(independence_kind: "derives-from", independence_of: b[:id],
                           independence_set_by: "model")
    plant_line(kind: "accumulation", sources: [a, b])
    owed = lines
    assert_equal 1, owed.size, "A→B→A is one channel (UNION, never UNION ALL)"
    assert_equal 1, owed.first.fetch(:channels)
  end

  # ── (h) only supports edges reach sources ────────────────────────────

  def test_an_undercuts_edge_from_a_leaf_does_not_add_a_channel
    first = source(independence_kind: "independent")
    second = source(independence_kind: "independent")
    root = plant_line(kind: "accumulation", sources: [first, nil])
    leaf = conn[:claim_derivations].where(quest_id: @quest_id, claim_id: root, position: 2)
                                    .first[:parent_claim_id]
    anchor(leaf, second, relation: "undercuts")
    owed = lines
    assert_equal 1, owed.size, "an undercutting source is not a supporting LINE"
    assert_equal 1, owed.first.fetch(:channels)

    conn[:evidence_edges].where(quest_id: @quest_id, claim_id: leaf)
                         .update(relation: "supports")
    assert_empty lines, "the same edge as a support: two channels → not owed"
  end

  # ── (i) an open derivation is not a line ─────────────────────────────

  def test_a_claim_whose_derivation_is_not_path_closed_is_not_a_line
    anchored = claim("the anchored parent", terminal: "primary-empirical")
    anchor(anchored, source(independence_kind: "independent"))
    bare = claim("the bare parent") # no terminal, no derivation, no open entry
    root = claim("P: the accumulation claim")
    derive(root, anchored, position: 1, kind: "accumulation")
    derive(root, bare, position: 2, kind: "accumulation")
    link(root, chapter)
    refute conn[:v_path_status].where(claim_id: root).first[:path_closed], "the bare parent leaves it open"
    assert_empty lines
  end

  def test_a_closed_derivation_whose_leaves_reach_no_source_is_owed_with_zero_channels
    plant_line(kind: "synthesis", sources: [nil, nil])
    owed = lines
    assert_equal 1, owed.size, "typed terminals with no evidence edge reach no source: zero channels"
    assert_equal 0, owed.first.fetch(:channels)
  end

  # ── (j) owed once, listed twice (the SettleQueue convention) ─────────

  def test_a_line_under_two_active_chapters_counts_once_and_lists_twice
    first = source(independence_kind: "independent")
    copy = source(independence_kind: "derives-from", independence_of: first[:id])
    root = plant_line(kind: "accumulation", sources: [first, copy], position: 1)
    link(root, chapter(position: 2, title: "the second chapter"))
    assert_equal 1, queue.count(quest_id: @quest_id), "the count is the DISTINCT lines"
    owed = lines
    assert_equal [1, 2], owed.map { |r| r.fetch(:position) }, "one row per chapter, position order"
    assert_equal [root], owed.map { |r| r.fetch(:claim_id) }.uniq
  end

  # ── (k) the queue is quest-scoped ────────────────────────────────────

  def test_another_quests_line_owes_this_quest_nothing
    first = source(quest_id: other_quest, independence_kind: "independent")
    copy = source(quest_id: other_quest, independence_kind: "derives-from",
                  independence_of: first[:id])
    plant_line(kind: "accumulation", sources: [first, copy], quest_id: other_quest)
    assert_empty lines, "another quest's corpus is never owed here"
    assert_equal 0, queue.count(quest_id: @quest_id)
    assert_equal 1, lines(quest_id: other_quest).size
  end

  # ── (l) the size is the settle side + the lines; the listing is honest ─

  def test_count_is_the_settle_count_plus_the_distinct_lines
    plant_need # the settle side: one need filed beside a chapter
    first = source(independence_kind: "independent")
    copy = source(independence_kind: "derives-from", independence_of: first[:id])
    plant_line(kind: "accumulation", sources: [first, copy])
    assert_equal 1, Kquest::Queries::SettleQueue.new(conn: conn).count(quest_id: @quest_id)
    assert_equal 2, queue.count(quest_id: @quest_id), "settle (1) + lines (1)"
  end

  def test_list_passes_the_settle_side_through_and_caps_the_lines_honestly
    plant_need(need: "the owed question")
    one = source
    plant_line(kind: "accumulation", sources: [one, one], position: 1)
    plant_line(kind: "synthesis", sources: [one, one], position: 2)
    plant_line(kind: "accumulation", sources: [one, one], position: 3)
    listing = queue.list(quest_id: @quest_id, cap: 2)
    assert_equal 4, listing.fetch(:count), "the settle side (1) + three lines"
    assert_equal 1, listing.fetch(:needs).size
    assert_equal 0, listing.fetch(:needs_more)
    assert_equal [], listing.fetch(:claims)
    assert_equal 0, listing.fetch(:claims_more)
    assert_equal 3, listing.fetch(:lines_count)
    assert_equal 2, listing.fetch(:lines).size
    assert_equal 1, listing.fetch(:lines_more), "the honest (+N more), never silent truncation"
    assert_equal listing.fetch(:count), queue.count(quest_id: @quest_id), "one reader, one number"
  end

  def test_lines_are_ordered_by_quest_seq_then_chapter_position
    one = source
    two_chapters = plant_line(kind: "accumulation", sources: [one, one], position: 2)
    link(two_chapters, chapter(position: 1))
    later = plant_line(kind: "accumulation", sources: [one, one], position: 1)
    owed = lines
    assert_equal [two_chapters, two_chapters, later], owed.map { |r| r.fetch(:claim_id) },
                 "quest_seq first, then chapter position"
    assert_equal [1, 2, 1], owed.map { |r| r.fetch(:position) }
  end
end

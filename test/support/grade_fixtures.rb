# frozen_string_literal: true

require_relative "orchestrator_fixtures"
require_relative "pipeline_fixtures"

# The grade view's fixture chassis (quest restructure stage 2, I22
# `report-view`): an OrchestratorFixtures tenancy, direct inserts, NO
# ToolRig — the corroborate_queue_test shape, shared by the grade query's,
# the sample's and the two page routes' tests. Every helper is find-or-create
# against the schema's unique keys. Mixin: `include GradeFixtures` after
# `setup`/`teardown` call `grade_setup` / `OrchestratorFixtures.cleanup`.
module GradeFixtures
  SNAPSHOT = ("source bytes " * 256).freeze # 3584 bytes: every fixture range slices it

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def grade_setup
    OrchestratorFixtures.sweep_all(conn)
    setup_db if respond_to?(:setup_db)
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @seq = 0
    @range = 0
  end

  def grade_teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def chapter(position: 1, title: "the chapter", state: "active", quest_id: @quest_id)
    existing = conn[:chapters].where(quest_id: quest_id, position: position).first
    return existing[:id] if existing

    conn[:chapters].insert(user_id: @user_id, quest_id: quest_id, position: position,
                           title: title, state: state, source: "test")
    conn[:chapters].where(quest_id: quest_id, position: position).first[:id]
  end

  # Every claim text carries the running counter (uq_claims_quest_canonical).
  def claim(text, terminal: nil, quest_id: @quest_id, seq: nil)
    id = PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: quest_id,
                                     seq: seq || (@seq += 1), text: "#{text} ##{seq || @seq}")
    if terminal
      conn[:claims].where(id: id).update(terminal_type: terminal, terminal_basis: "fixture")
    end
    id
  end

  def source(independence_kind: "unknown", independence_of: nil, quest_id: @quest_id, snapshot: SNAPSHOT)
    minted = OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: quest_id,
                                              snapshot: snapshot, title: "a fixture source")
    conn[:sources].where(id: minted[:id])
                   .update(independence_kind: independence_kind,
                           independence_of: independence_of,
                           independence_set_by: independence_of ? "model" : "unknown")
    minted.merge(quest_id: quest_id)
  end

  # A reading on a source wired to a claim: the evidence row (a fresh byte
  # range each time) + its edge. The reading names the slice so the span
  # route's bytes can be checked against it.
  def anchor(claim_id, src, relation: "supports", text: nil)
    start = (@range += 1) * 16
    body = text || src[:text].byteslice(start, 8)
    evidence_id = conn[:evidence].insert(
      user_id: @user_id, quest_id: src[:quest_id], source_id: src[:id],
      reading: body, byte_start: start, byte_end: start + body.bytesize,
      snapshot_byte_count: SNAPSHOT.bytesize
    )
    position = conn[:evidence_edges].where(claim_id: claim_id).count + 1
    conn[:evidence_edges].insert(user_id: @user_id, quest_id: src[:quest_id],
                                 evidence_id: evidence_id, relation: relation,
                                 claim_id: claim_id, position: position)
    evidence_id
  end

  def derive(claim_id, parent_claim_id, position:, kind:, quest_id: @quest_id)
    conn[:claim_derivations].insert(user_id: @user_id, quest_id: quest_id, claim_id: claim_id,
                                    parent_claim_id: parent_claim_id, position: position,
                                    kind: kind, kind_set_by: "model")
  end

  def link(claim_id, chapter_id, quest_id: @quest_id, role: "supporting", cosine: nil)
    conn[:chapter_claims].insert(user_id: @user_id, quest_id: quest_id, chapter_id: chapter_id,
                                 claim_id: claim_id, role: role, set_by: "operator", cosine: cosine)
  end

  # A terminal claim anchored to one source per entry of `sources` (a nil
  # entry: no anchor).
  def terminal_claim(text, sources:, type: "primary-empirical", quest_id: @quest_id)
    id = claim(text, terminal: type, quest_id: quest_id)
    Array(sources).each { |src| anchor(id, src) if src }
    id
  end

  # A path-closed derivation: the root derives, as `kind`, from one typed
  # terminal parent per entry of `parents` (each a source, or nil); the
  # root's OWN anchors are `own` (sources). Returns the root's claim id.
  def derived_claim(text, kind:, parents:, own: [], quest_id: @quest_id)
    root = claim(text, quest_id: quest_id)
    parents.each_with_index do |src, i|
      parent = terminal_claim("parent of #{text}", sources: [src], quest_id: quest_id)
      derive(root, parent, position: i + 1, kind: kind, quest_id: quest_id)
    end
    own.each { |src| anchor(root, src) }
    root
  end

  def grade_rows(quest_id: @quest_id)
    Kquest::Queries::ClaimGrade.new(conn: conn).rows(quest_id: quest_id)
  end

  def grade_of(claim_id, quest_id: @quest_id)
    grade_rows(quest_id: quest_id).find { |r| r[:claim_id] == claim_id }&.fetch(:grade)
  end
end

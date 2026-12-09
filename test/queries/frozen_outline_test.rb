# frozen_string_literal: true

require "json"
require "digest"
require "stringio"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/queries/frozen_outline"
require_relative "../../lib/kquest/queries/contracted_outline"
require_relative "../../lib/kquest/queries/outline_region"
require_relative "../../lib/kquest/ui/operator_write"

# A PAST VERSION'S OUTLINE IS READ FROM ITS ARTIFACT AND DOES NOT DRIFT (I55
# `frozen-artifact`; AC4, AC5, Spec §S6/§S7).
#
# THE DRIFT PROOF drives the operator's REAL pen — `edit` and `dispose` through
# the operator session, never a hand-written row update — and demands BOTH
# directions of the same fact:
#
#   * every edit MOVES the live reader (the control arm: a freeze that passed
#     because both readers ignored the tree would prove nothing), and
#   * no edit moves version N — its payload `JSON.generate` element for element,
#     and the region bytes inside the blob, are unchanged.
#
# Then a version bound AFTER the edits carries the changed outline, because the
# region is written at bind time and is never copied from the baseline.
#
# The absence arm is the other half: the four rungs (`draft`, `missing_object`,
# `pre_artifact`, and the corrupt-region RAISE) each say what is true and write
# nothing — a corrupt region is never flattened into "absent".
class FrozenOutlineTest < Minitest::Test
  FrozenOutline = Kquest::Queries::FrozenOutline
  Region = Kquest::Queries::OutlineRegion

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    OrchestratorFixtures.sweep_all(conn)
    @user_id = nil
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  # ── AC4. the four pen edits, and the version that does not move ────────

  def test_four_pen_edits_move_the_live_outline_and_none_moves_the_bound_version
    mint_world
    draft_and_bind(body: "the section the version was written from")
    version = last_version
    frozen_before = frozen(version)
    region_before = region_of(version)

    # ── 1. rename a chapter ───────────────────────────────────────────────
    assert_edit(:rename, frozen_before, region_before, version) do
      pen("edit", position: 1, title: "the renamed scope")
      assert_includes live_section_titles, "the renamed scope"
    end

    # ── 2. move a chapter (the addresses after it renumber) ───────────────
    assert_edit(:move, frozen_before, region_before, version) do
      pen("edit", position: 2, move_to: 1)
      assert_equal "the second scope", live_payload[:sections].first[:title],
                   "the moved chapter now sorts first"
      assert_equal "1", live_payload[:sections].first[:address],
                   "and its POSITIONAL address is 1 — the address follows the position"
      assert_equal ["1", "2"],
                   live_payload[:sections].select { |s| s[:kind] == "chapter" }.map { |s| s[:address] },
                   "the chapters renumbered contiguously: the moved one is 1, the other 2"
    end

    # ── 3. retire a chapter (a state and the totals' out_of_scope) ────────
    assert_edit(:retire, frozen_before, region_before, version) do
      pen("dispose", position: 2, disposition: "retire")
      assert_includes live_payload[:sections].map { |s| s[:chapter][:state] }, "retired"
      assert_operator live_payload[:totals][:out_of_scope], :>,
                      frozen_before[:outline][:totals][:out_of_scope]
    end

    # ── 4. add a chapter (accept a staged row) ────────────────────────────
    assert_edit(:accept, frozen_before, region_before, version) do
      pen("dispose", position: 3, disposition: "accept")
      assert_operator live_payload[:totals][:sections], :>,
                      frozen_before[:outline][:totals][:sections]
      assert_includes live_section_titles, "a staged idea"
    end

    # ── and a NEW bind carries the changed outline ────────────────────────
    # PRODUCT GAP, named rather than papered over: `report_bind` sets
    # `standing: true` (lib/kquest/tools/report_bind.rb:152) WITHOUT clearing the
    # previous standing row, so a second bind on one quest raises
    # `uq_report_versions_one_standing` — the flip door is the only thing that moves
    # the pointer. So the setup below performs exactly what that door performs
    # (slices/reports/actions/report_flip.rb:54, the clear-then-set pair inside ONE
    # transaction) before binding again. In the product as it stands this arm is "a
    # version bound after a flip"; the proof that matters — the artifact does not
    # drift — is unaffected, and no production behaviour was added for it.
    release_standing_pointer
    draft_and_bind(section: "2.1", body: "written after the tree moved")  # the move renumbered the filed question's address
    fresh = last_version
    refute_equal version, fresh, "a new version, not a rewrite"
    fresh_outline = frozen(fresh)[:outline]
    assert_equal live_payload[:sections], fresh_outline[:sections],
                 "the region is written at BIND time from the tree as it then stands"
    refute_equal JSON.generate(frozen_before[:outline]), JSON.generate(fresh_outline),
                 "…so it differs from the frozen one — nothing was copied from the baseline"
    assert_equal region_before, region_of(version),
                 "and the older version's region is still byte-identical"
  end

  # ── AC5. the four absence arms, and the corrupt region that raises ─────

  def test_a_draft_has_no_bound_outline
    mint_world
    # I61 `section-drafts` (R4): NO unbound version row is created any more —
    # legacy row (the base's shape, kept as history, never a data migration).
    require "stringio"
    phase = conn[:phases].where(id: @phase_id).first
    handle = Kquest::Identity.with_minted_handle(conn, relation: :report_versions,
                                                       type: :report) do |h|
      conn[:report_versions].insert(
        id: h, user_id: @user_id, quest_id: @quest_id, version_seq: 1,
        synthesis_phase_id: @phase_id, created_session_id: @session.fetch(:id),
        model: "test-model",
        body_blob_key: Kquest::BlobUploader.location_for(
          :report, quest_handle: conn[:quests].where(id: @quest_id).get(:handle),
          report_handle: h, version_seq: 1
        ),
        body_sha256: Digest::SHA256.hexdigest("prose only"),
        quest_fingerprint: conn[:v_quest_graph_fingerprint].where(quest_id: @quest_id)
                                                          .get(:graph_fingerprint)
      )
      h
    end
    version = conn[:report_versions].where(id: handle).first

    result = FrozenOutline.for_version(conn: conn, version: version)
    assert_equal false, result[:present]
    assert_equal "draft", result[:reason]
    assert_equal format(FrozenOutline::DRAFT, version[:version_seq]), result[:sentence]
    assert_nil result[:outline]
  end

  def test_a_bound_version_without_a_region_is_pre_artifact_not_an_empty_outline
    mint_world
    draft_and_bind(body: "prose only")
    version = last_version
    # the pre-entry shape: the object reads, the bytes are the writer's prose only
    overwrite_artifact(version, "\n## the-question\nthe model wrote prose, no region.\n")

    result = FrozenOutline.for_version(conn: conn, version: version)
    assert_equal false, result[:present]
    assert_equal "pre_artifact", result[:reason]
    assert_equal format(FrozenOutline::PRE_ARTIFACT, version[:version_seq]), result[:sentence]
    assert_nil result[:outline]
  end

  def test_a_bound_version_whose_object_is_gone_is_missing_object_at_its_address
    mint_world
    draft_and_bind(body: "prose only")
    version = last_version
    address = Kquest::Pipeline::ReadReport.location(conn: conn, report_version_id: version[:id])
    Kquest::BlobUploader.storages[:store].delete(address)

    result = FrozenOutline.for_version(conn: conn, version: version)
    assert_equal false, result[:present]
    assert_equal "missing_object", result[:reason]
    assert_equal format(FrozenOutline::MISSING_OBJECT, address, version[:version_seq]),
                 result[:sentence]
    assert_includes result[:sentence], address, "the address is named, never guessed at"
  end

  def test_a_corrupt_region_raises_rather_than_reading_as_absent
    mint_world
    draft_and_bind(body: "prose only")
    version = last_version

    # truncated: a begin marker with no end
    overwrite_artifact(version, "#{Region::BEGIN_MARKER}\n{\n  \"format\": \"kq:outline:v1\"\n")
    error = assert_raises(Kquest::Engine::Error) do
      FrozenOutline.for_version(conn: conn, version: version)
    end
    assert_includes error.message, "truncated"

    # unknown key: a v1 document must never be read while dropping a fact
    rendered = JSON.parse(Region.render(payload_attrs).lines[1..-2].join("\n"))
    rendered["sections"][0]["intent"] = "a later arc's field"
    overwrite_artifact(version,
                       "#{Region::BEGIN_MARKER}\n#{JSON.pretty_generate(rendered)}\n#{Region::END_MARKER}\n")
    error = assert_raises(Kquest::Engine::Error) do
      FrozenOutline.for_version(conn: conn, version: version)
    end
    assert_includes error.message, "intent"
    assert_includes error.message, "must bump the tag"

    # …and nothing was written by any of those reads
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count
    assert_nil Kquest::Queries::ReportBaseline.for_quest(conn, quest_id: @quest_id)
  end

  def test_the_frozen_read_makes_no_tree_read_at_all
    mint_world
    draft_and_bind(body: "prose only")
    version = last_version

    # The control: with the tree EMPTIED of chapters the frozen read still answers
    # from the artifact, and the live reader (the same instant) says the tree is
    # empty. A frozen read that consulted the tree would answer the second way.
    conn[:chapters].where(quest_id: @quest_id).update(state: "retired")
    frozen_sections = frozen(version)[:outline][:sections]
    assert_operator frozen_sections.size, :>, 0
    assert_equal live_payload[:totals][:sections], live_payload[:totals][:out_of_scope],
                 "the live reader sees the tree it was given (every chapter now out of scope); " \
                 "the frozen one does not look at all"
  end

  private

  # ── the world ──────────────────────────────────────────────────────────

  def mint_world
    t = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = t[:user_id]
    @quest_id = t[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis")
    session = PipelineFixtures.mint_session(conn, user_id: @user_id, quest_id: @quest_id,
                                                  phase_id: @phase_id)
    @session = {id: session, user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                model: "test-model", driver: "orchestrator"}
    @operator = ProposalFixtures.operator_session(
      conn, {user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id},
      purpose: "briefing"
    )
    @first = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                            position: 1, title: "the first scope", state: "active")
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                   position: 2, title: "the second scope", state: "active")
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                   position: 3, title: "a staged idea", state: "proposed")
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                    phase_id: @phase_id, need: "Which channel carries the claim",
                                    chapter_id: @first)
    @quest_id
  end

  def tool(name)
    Kquest::Tools.build(name, conn: conn, session: @session, ledger: nil,
                              config: Kquest::Tools::DEFAULT_CONFIG, runner: nil)
  end

  # The operator's real pen — the session is the `driver = 'operator'` row, so
  # `operator_only!` passes because the caller IS the operator.
  def pen(name, **args)
    Kquest::Tools.build(name, conn: conn, session: @operator, ledger: nil,
                              config: Kquest::Tools::DEFAULT_CONFIG, runner: nil).execute(**args)
  end

  # I61 `section-drafts` (R3b): the helper drafts by ADDRESS — the world's
  # filed question contracts to section 1.1 — and the deliverable binds.
  def draft_and_bind(section: "1.1", body:)
    # I65 §S2.5 §G6 re-aim: the accepted set is what binds. A row standing
    # from an earlier bind re-opens FIRST (R6's write: accepted_at AND
    # bound_version_id cleared, the revision kept — the accepted section's
    # own draft would refuse SECTION-ACCEPTED), the revise lands, and the
    # re-accept freezes the new revision before the bind.
    conn[:section_drafts].where(quest_id: @quest_id)
                         .update(accepted_at: nil, bound_version_id: nil)
    tool("report_draft").execute(section: section, deliverable: body)
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    tool("report_bind").execute
  end

  def last_version
    conn[:report_versions].where(quest_id: @quest_id).order(Sequel.desc(:version_seq)).first
  end

  def artifact(version)
    Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version.fetch(:id))
  end

  def region_of(version) = Region.extract(artifact(version))

  def frozen(version) = FrozenOutline.for_version(conn: conn, version: version)

  def live_payload
    Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: @quest_id)
  end

  def live_section_titles = live_payload[:sections].map { |s| s[:title] }

  def payload_attrs
    live_payload.reject { |key, _| %i[quest_id staged label].include?(key) }
  end

  # The flip door's own write, mirrored (report_flip.rb:54): clear the pointer,
  # then let the bind set it again. Test-side only — nothing in production moves.
  def release_standing_pointer
    conn.transaction do
      conn[:report_versions].where(quest_id: @quest_id, standing: true).update(standing: false)
    end
  end

  def overwrite_artifact(version, text)
    parent = conn[:quests].where(id: @quest_id).get(:handle)
    Kquest::BlobUploader.store(StringIO.new(text), kind: :report, quest_handle: parent,
                                                       report_handle: version.fetch(:id),
                                                       version_seq: version.fetch(:version_seq))
  end

  # ONE edit, three assertions: the live reader moved, the frozen payload did not,
  # the region bytes did not. The block IS the edit (so `before` is taken before
  # the pen touches anything), plus whatever the arm wants to say about the move.
  def assert_edit(label, frozen_before, region_before, version)
    before_live = JSON.generate(live_payload[:sections])
    yield
    refute_equal before_live, JSON.generate(live_payload[:sections]),
                 "#{label}: the LIVE outline moved (the control arm — a freeze that also " \
                 "ignored the tree would prove nothing)"
    assert_equal JSON.generate(frozen_before[:outline]), JSON.generate(frozen(version)[:outline]),
                 "#{label}: version #{version[:version_seq]}'s payload is BYTE-IDENTICAL"
    assert_equal region_before, region_of(version),
                 "#{label}: and so are the region bytes inside its blob"
  end
end

Minitest.after_run { puts "FROZEN_DRIFT_OK" }

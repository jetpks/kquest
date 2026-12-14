# frozen_string_literal: true

require_relative "../actions/action_test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"

# THE PEN'S THREE WRITE DOORS, END TO END (I51 `briefing-pen`; AC6/AC7, Spec
# §S3.6, BRIEF §6 L20). Through HTTP only: propose → dispose → propose, the
# operator's own add landing STAGED, the retire/restore round trip through the
# outline's own numbers, the renumber, and the session requirement every door
# shares. The page never mutates: each door composes the ONE audited funnel
# (`OperatorWrite.write!`), so the tool's reply is the flash and the tool's
# refusals are the 422s.
class QuestBriefingPenTest < Minitest::Test
  include ActionTestHelper

  def setup
    OrchestratorFixtures.sweep_all(conn)
    Kquest::Engine::SessionSupervisor.registry_clear
    setup_db
    OmniAuth.config.test_mode = true
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    sign_in_as_owner
    open_briefing
  end

  def teardown
    OmniAuth.config.mock_auth[:github] = :csrf_detected
    Kquest::Engine::SessionSupervisor.registry_clear
    OrchestratorFixtures.cleanup(conn, user_id: @tenancy[:user_id])
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  Owner = Struct.new(:id, :github_uid, :username, :name, :email, :avatar_url, keyword_init: true)

  def sign_in_as_owner
    row = conn[:users].where(id: @tenancy[:user_id]).first
    sign_in(Owner.new(id: row[:id], github_uid: row[:github_uid], username: row[:username],
                      name: row[:name], email: row[:email], avatar_url: row[:avatar_url]))
  end

  def quest_id = @tenancy[:quest_id]
  def quest_row = conn[:quests].where(id: quest_id).first

  def open_briefing
    Kquest::Ui::OperatorWrite.open_session!(
      conn, user: {id: @tenancy[:user_id], username: "the-operator"},
      quest: quest_row, purpose: "briefing"
    )
  end

  def post_propose(**params) = post("/quests/#{quest_id}/briefing/propose", params: params)
  def post_dispose(**params) = post("/quests/#{quest_id}/briefing/dispose", params: params)
  def post_edit(**params) = post("/quests/#{quest_id}/briefing/edit", params: params)

  def chapters = conn[:chapters].where(quest_id: quest_id).order(:position).to_a
  def outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)

  def flash_of(headers)
    # The PRG redirect carries the notice in the session cookie; the tests below
    # assert the ROW (the record), and the 422 bodies carry the words.
    headers["location"]
  end

  # ── the loop: propose (staged) → dispose accept → propose ─────────────

  def test_the_operator_adds_a_chapter_it_lands_staged_and_they_accept_it
    status, headers, = post_propose(question: "where does the rum come from?",
                                    title: "The rum", expansion: "aspect",
                                    reason: "the operator's first cut")

    assert_equal 302, status
    assert_equal "/quests/#{quest_id}/briefing", flash_of(headers)
    staged = chapters.first
    assert_equal "proposed", staged.fetch(:state), "the operator's own add lands STAGED"
    assert_equal "operator", staged.fetch(:expansion_set_by)
    assert_equal "propose:operator", staged.fetch(:source),
                 "the row says whose hand staged it (§S4.3)"

    status, = post_dispose(position: staged.fetch(:position), disposition: "accept")

    assert_equal 302, status
    assert_equal "active", chapters.first.fetch(:state)
    assert_equal 1, outline[:totals][:sections], "an accepted chapter is a section"
    assert_equal 1, outline[:totals][:owed], "and it is owed (it has nothing below it)"
    assert_equal 0, outline[:staged].size
  end

  def test_the_loop_runs_propose_dispose_propose_without_hitting_the_pace
    post_propose(question: "first", title: "one", expansion: "aspect", reason: "r")
    post_propose(question: "second", title: "two", expansion: "aspect", reason: "r")
    post_dispose(position: 1, disposition: "accept")

    status, _, body = post_propose(question: "third", title: "three", expansion: "aspect",
                                   reason: "r")

    assert_equal 302, status, "a disposal frees the pace — the refusal counts rows still staged"
    assert_equal %w[active proposed proposed], chapters.map { |c| c.fetch(:state) }
    _ = body
  end

  # ── retire → not owed / not a section; restore reverses it ────────────

  def test_retire_moves_the_chapter_out_of_scope_and_restore_brings_it_back
    post_propose(question: "one", title: "one", expansion: "aspect", reason: "r")
    post_dispose(position: 1, disposition: "accept")
    before = outline

    status, = post_dispose(position: 1, disposition: "retire")

    assert_equal 302, status
    after = outline
    assert_equal "retired", chapters.first.fetch(:state)
    assert_equal before[:totals][:owed] - 1, after[:totals][:owed], "not owed"
    assert_equal before[:totals][:out_of_scope] + 1, after[:totals][:out_of_scope],
                 "and counted out_of_scope — measured through the door"
    assert_equal before[:totals][:sections], after[:totals][:sections],
                 "the document still carries its address (a retirement is reversible)"

    post_dispose(position: 1, disposition: "restore")

    assert_equal "active", chapters.first.fetch(:state)
    assert_equal before, outline, "restore reverses it byte-for-byte"
  end

  # ── the renumber ──────────────────────────────────────────────────────

  def test_edit_move_to_renumbers_through_the_door
    post_propose(question: "one", title: "one", expansion: "aspect", reason: "r")
    post_propose(question: "two", title: "two", expansion: "aspect", reason: "r")
    post_dispose(position: 1, disposition: "accept")
    post_dispose(position: 2, disposition: "accept")

    status, _, body = post_edit(position: 2, move_to: 1, title: "two, renamed")

    assert_equal 302, status, "body: #{Array(body).join}"
    assert_equal [[1, "two, renamed"], [2, "one"]], chapters.map { |c| [c[:position], c[:title]] }
    assert_equal %w[1 2], outline[:sections].map { |s| s[:address] },
                 "the addresses are positional: the moved row is 1 now"
  end

  # ── every refusal is the tool's own words, 422 ────────────────────────

  def test_the_doors_refuse_with_the_tools_own_teaching_text
    status, _, body = post_dispose(disposition: "accept")
    assert_equal 422, status
    assert_includes Array(body).join, "TARGET-REQUIRED"

    post_propose(question: "one", title: "one", expansion: "aspect", reason: "r")
    status, _, body = post_edit(position: 1, move_to: 5)
    assert_equal 422, status
    assert_includes Array(body).join, "POSITION-UNKNOWN"

    status, _, body = post_propose(question: "q", title: "t", expansion: "sideways", reason: "r")
    assert_equal 422, status
    assert_includes Array(body).join, "STANCE-UNKNOWN"
  end

  def test_every_pen_door_requires_an_open_briefing_session
    Kquest::Ui::OperatorWrite.end_session!(conn, quest_id: quest_id)

    [
      post_propose(question: "q", title: "t", expansion: "aspect", reason: "r"),
      post_dispose(position: 1, disposition: "accept"),
      post_edit(position: 1, title: "t")
    ].each do |status, _, body|
      assert_equal 422, status
      assert_includes Array(body).join, "no open briefing session"
      assert_includes Array(body).join, "the pen writes through a session"
    end
    assert_empty chapters, "and every door wrote nothing"
  end

  # ── the count is a signal, never a refusal (AC7) ──────────────────────

  def test_sixty_proposals_finalize_with_no_count_refusal_on_any_path
    60.times do |i|
      status, = post_propose(question: "question #{i + 1}", title: "chapter #{i + 1}",
                             expansion: "aspect", reason: "the operator's batch #{i + 1}",
                             operator_asked: "true")
      assert_equal 302, status, "proposal #{i + 1} is not refused on a count"
    end
    assert_equal 60, chapters.size
    chapters.first(60).each do |row|
      status, = post_dispose(position: row.fetch(:position), disposition: "accept")
      assert_equal 302, status, "accepting #{row.fetch(:position)} is not refused on a count"
    end

    status, = post("/quests/#{quest_id}/briefing/finalize", params: {})

    assert_equal 302, status, "sixty accepted chapters finalize — the guard is a ZERO, not a cap"
    finalized = conn[:sessions].where(quest_id: quest_id).order(Sequel.desc(:started_at)).first
    refute_nil finalized.fetch(:finalized_at)
  end
end

Minitest.after_run { puts "PEN_DOORS_OK" }

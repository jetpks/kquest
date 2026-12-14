# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# THE ONE PLACE A θ BECOMES A BAND (I47 `theta-replaces-mode`; BRIEF §6 L5,
# §4.2; AC2/AC3). `Kquest::Queries::Theta` carries the three values, the two
# stops, the band table of §S3 and the RESOLUTION: a chapter's own θ, else the
# quest's, with `inherited` reported honestly. A chapter's θ is a DERIVATION,
# never a stored duplicate — an unset chapter stores NULL and nothing writes
# it. An unknown θ is a teaching refusal naming the three admitted values.
class ThetaResolutionTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def theta = @theta ||= Kquest::Queries::Theta.new(conn: conn)

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, theta: "balanced", stop: "scope-complete")
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def chapter(position: 1, theta: nil, set_by: nil, reason: nil, title: "chapter #{position}")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active", source: "test",
                           theta: theta, theta_set_by: set_by, theta_reason: reason)
    conn[:chapters].where(quest_id: @quest_id, position: position).first
  end

  # ── the vocabulary and the table (§S3, stated once) ───────────────────

  def test_the_three_values_and_the_two_stops
    assert_equal %w[depth balanced breadth], Kquest::Queries::Theta::THETAS
    assert_equal %w[scope-complete churn], Kquest::Queries::Theta::STOPS
  end

  def test_the_band_table_is_s3_exactly
    assert_equal %w[depth balanced breadth], Kquest::Queries::Theta::BAND.keys
    assert_equal({"depth" => {"kind" => "corroborate", "effort" => "full", "fan_out" => 1},
                  "balanced" => {"kind" => "settle", "effort" => "full", "fan_out" => 2},
                  "breadth" => {"kind" => "explore", "effort" => "light", "fan_out" => 4}},
                 Kquest::Queries::Theta::BAND.transform_values do |b|
                   {"kind" => b.fetch(:kind), "effort" => b.fetch(:effort), "fan_out" => b.fetch(:fan_out)}
                 end,
                 "the kind, the effort word and the fan-out CEILING, per θ")
    assert_includes Kquest::Queries::Theta::BAND.fetch("depth").fetch(:order), "DFS"
    assert_includes Kquest::Queries::Theta::BAND.fetch("balanced").fetch(:order), "mixed"
    assert_includes Kquest::Queries::Theta::BAND.fetch("balanced").fetch(:order), "record one line of why"
    assert_includes Kquest::Queries::Theta::BAND.fetch("breadth").fetch(:order), "BFS"
  end

  def test_kind_for_and_band_read_the_same_row
    Kquest::Queries::Theta::THETAS.each do |value|
      assert_equal Kquest::Queries::Theta::BAND.fetch(value), theta.band(value)
      assert_equal Kquest::Queries::Theta::BAND.fetch(value).fetch(:kind), theta.kind_for(value)
    end
  end

  def test_an_unknown_theta_is_a_teaching_refusal_naming_the_three
    err = assert_raises(Kquest::Engine::Error) { theta.band("sideways") }
    assert_includes err.message, "unknown theta \"sideways\""
    Kquest::Queries::Theta::THETAS.each { |v| assert_includes err.message, v, "the refusal names #{v}" }
    assert_raises(Kquest::Engine::Error) { theta.kind_for(nil) }
    assert_raises(Kquest::Engine::Error) { theta.band(:depth_x) }
  end

  # ── the quest's values ────────────────────────────────────────────────

  def test_quest_returns_the_dial_the_axis_and_the_provenance
    conn[:quests].where(id: @quest_id).update(theta: "depth", stop: "churn",
                                              theta_set_by: "model", theta_reason: "warrant first")
    assert_equal({theta: "depth", stop: "churn", set_by: "model", reason: "warrant first"},
                 theta.quest(quest_id: @quest_id))
  end

  def test_values_carries_the_resolved_band
    conn[:quests].where(id: @quest_id).update(theta: "breadth")
    values = theta.values(quest_id: @quest_id)
    assert_equal %w[breadth scope-complete], [values.fetch(:theta), values.fetch(:stop)]
    assert_equal Kquest::Queries::Theta::BAND.fetch("breadth"), values.fetch(:band)
  end

  def test_an_absent_quest_is_a_loud_error
    assert_raises(Kquest::Engine::Error) { theta.quest(quest_id: SecureRandom.uuid) }
  end

  # ── the chapter's θ: an override, or a DERIVATION ─────────────────────

  def test_an_unset_chapter_inherits_the_quests_value_and_provenance
    conn[:quests].where(id: @quest_id).update(theta: "depth", theta_set_by: "operator",
                                              theta_reason: "the operator's call")
    chapter(position: 1, title: "the inherited one")

    resolved = theta.chapters(quest_id: @quest_id).first
    assert_equal "depth", resolved.fetch(:theta)
    assert_equal true, resolved.fetch(:inherited)
    assert_equal "operator", resolved.fetch(:set_by), "the quest's provenance rides an inherited chapter"
    assert_equal "the operator's call", resolved.fetch(:reason)
    assert_nil conn[:chapters].where(quest_id: @quest_id).first[:theta],
               "NOTHING is written — chapters.theta stays NULL (a derivation, never a copy)"
  end

  def test_a_chapter_override_reports_its_own_value_and_provenance
    conn[:quests].where(id: @quest_id).update(theta: "balanced", theta_set_by: "operator",
                                              theta_reason: "the quest default")
    chapter(position: 1, title: "the wide one", theta: "breadth", set_by: "model",
            reason: "this chapter's uncertainty is high")

    resolved = theta.chapters(quest_id: @quest_id).first
    assert_equal "breadth", resolved.fetch(:theta)
    assert_equal false, resolved.fetch(:inherited)
    assert_equal "model", resolved.fetch(:set_by)
    assert_equal "this chapter's uncertainty is high", resolved.fetch(:reason)
  end

  def test_chapters_come_back_in_position_order_with_every_field
    chapter(position: 3, title: "third")
    chapter(position: 1, title: "first", theta: "depth", set_by: "operator", reason: "deep here")
    chapter(position: 2, title: "second")

    rows = theta.chapters(quest_id: @quest_id)
    assert_equal [1, 2, 3], rows.map { |r| r.fetch(:position) }
    assert_equal ["first", "second", "third"], rows.map { |r| r.fetch(:title) }
    assert_equal [false, true, true], rows.map { |r| r.fetch(:inherited) }
    assert_equal %w[depth balanced balanced], rows.map { |r| r.fetch(:theta) }
    assert_equal %w[operator operator operator], rows.map { |r| r.fetch(:set_by) }
    rows.each do |row|
      assert_equal %i[id position title theta set_by reason inherited].sort, row.keys.sort,
                   "the row's shape is the contract"
    end
  end

  def test_removing_an_override_reverts_the_chapter_to_the_quests_band
    conn[:quests].where(id: @quest_id).update(theta: "depth")
    row = chapter(position: 1, theta: "breadth", set_by: "operator", reason: "wide for now")
    assert_equal false, theta.chapters(quest_id: @quest_id).first.fetch(:inherited)

    conn[:chapters].where(id: row[:id]).update(theta: nil, theta_set_by: nil, theta_reason: nil)
    resolved = theta.chapters(quest_id: @quest_id).first
    assert_equal true, resolved.fetch(:inherited), "back to the quest's value"
    assert_equal "depth", resolved.fetch(:theta)
    assert_equal "operator", resolved.fetch(:set_by)
    assert_nil resolved.fetch(:reason)
  end

  def test_a_chapter_of_another_quest_is_invisible
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "elsewhere")
    conn[:chapters].insert(user_id: other[:user_id], quest_id: other[:quest_id], position: 1,
                           title: "the foreign chapter", state: "active", source: "test")
    chapter(position: 1, title: "mine")

    rows = theta.chapters(quest_id: @quest_id)
    assert_equal ["mine"], rows.map { |r| r.fetch(:title) }
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other&.fetch(:user_id))
  end
end

Minitest.after_run { puts "THETA_RESOLUTION_OK" }

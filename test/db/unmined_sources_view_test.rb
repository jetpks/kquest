# frozen_string_literal: true

require_relative "../tools/texts_test"
require_relative "../support/orchestrator_fixtures"

# v_unmined_sources counts EVERY staged source (I01 DR-29, 2026-12-04 —
# migration `20261204090000_widen_v_unmined_sources_to_every_staged_role`).
#
# The view predated the R-003 amendment ("role is provenance, never a
# citation permission" — a briefing-staged `agenda` source is a citable
# corpus member like any fetched one) and kept `s.role = 'citable'`, so a
# quest whose whole staged corpus came in through the briefing read
# `decompose_remaining = 0` with most of it unmined (quest b43fa9be: 15 of
# 27 sources untouched, three of six chapters' worth). The counter feeds the
# decompose gate's own repeat row, so the blind spot was load-bearing.
#
# This file pins the widened count through the parity read the gate and the
# prompt both use (StatusSnapshot — never a second derivation), and the
# migration's down.
class UnminedSourcesViewTest < Minitest::Test
  include ToolRig

  MIGRATION = "20261204090000_widen_v_unmined_sources_to_every_staged_role.rb".freeze

  def setup
    mint
    @query = Kquest::Queries::StatusSnapshot.new(conn: conn)
  end

  def remaining
    @query.status_fields(user_id: @user_id, quest_id: @quest_id).fetch(:decompose_remaining)
  end

  def stage(role, snapshot)
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: snapshot, role: role)
  end

  def mine(source, snapshot)
    conn[:evidence].insert(user_id: @user_id, quest_id: @quest_id, source_id: source[:id],
                           reading: "a reading", byte_start: 0, byte_end: 5,
                           snapshot_byte_count: snapshot.bytesize)
  end

  def test_an_unmined_agenda_source_counts_exactly_like_an_unmined_citable_one
    agenda = stage("agenda", "agenda bytes")
    assert_equal 1, remaining, "an agenda source with no evidence is UNMINED (R-003: role is provenance)"

    citable = stage("citable", "fetched bytes")
    assert_equal 2, remaining, "one of each role, both unmined"

    mine(agenda, "agenda bytes")
    assert_equal 1, remaining, "the agenda source mined — only the citable one remains"

    mine(citable, "fetched bytes")
    assert_equal 0, remaining, "both mined — the counter reads 0"
  end

  def test_the_down_restores_the_pre_amendment_filter
    source = stage("agenda", "agenda bytes")
    assert_equal 1, remaining

    conn.transaction do
      conn.run(migration_sql(:down))
      assert_equal 0, conn[:v_unmined_sources].where(quest_id: @quest_id).count,
                   "down: agenda sources leave the count again"
      assert_equal 0, remaining
      raise Sequel::Rollback
    end
    assert_equal 1, conn[:v_unmined_sources].where(quest_id: @quest_id).count,
                 "rolled back — the widened view is whole"
    assert_equal 1, remaining
  end

  private

  def migration_sql(block)
    text = File.read(File.join(__dir__, "..", "..", "config", "db", "migrate", MIGRATION))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end
end

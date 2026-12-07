# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/orchestrator/phase_runner"

# I24 `map-visibility` (I05 DR-16) — SETTLE SEES THE MAP. The `settle`
# prompt's boundary state gains `MAP (unfiled, N): …` beside the SETTLE
# QUEUE — the SAME SettleQueue reader's complement, the same cap and
# overflow, `none unfiled` when empty. The unfiled are NOT owed: the guard
# (v_settle_queue) counts the filed only; a question becomes owed when the
# phase files it (the operator's ruling: settle may file; it's the honest
# shape). No other kind's prompt carries the line.
class SettleMapLineTest < Minitest::Test
  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    seed_rows
    chapter(position: 1, title: "the chapter")
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def seed_rows
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def config
    {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
     process: {}, model_config: {}, stop_rules: []}
  end

  def chapter(position:, title: "the chapter")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title, state: "active", source: "test")
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  def phase_id
    @phase_id ||= conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                                       round_no: 1, state: "complete",
                                       started_at: Time.now - 600, ended_at: Time.now - 540,
                                       created_at: Time.now - 600)
  end

  # An open need — FILED beside `position` when given, UNFILED otherwise.
  def need(seq:, u:, r:, position: nil)
    claim_id = conn[:claims].insert(
      user_id: @user_id, quest_id: @quest_id, quest_seq: seq, text: "a bare fixture claim #{seq}",
      urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    )
    row = {user_id: @user_id, quest_id: @quest_id, claim_id: claim_id, need: "question #{seq}",
           uncertainty: u, relevance: r, state: "open", spawned_by_phase_id: phase_id}
    if position
      row.merge!(chapter_id: conn[:chapters].where(quest_id: @quest_id, position: position).first[:id],
                 chapter_set_by: "operator")
    end
    conn[:frontier_entries].insert(row)
  end

  def instructions(kind = "settle")
    pid = kind == "settle" ? phase_id : conn[:phases].insert(
      user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: 90, state: "pending"
    )
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: pid).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: pid, model: "test-model"},
      config: config
    ).assemble_context(0).fetch(:instructions)
  end

  # filed: K2 (mass 12, ch.1); unfiled: K3 (mass 25), K1 (mass 9)
  def plant
    need(seq: 1, u: 3, r: 3)
    need(seq: 2, u: 3, r: 4, position: 1)
    need(seq: 3, u: 5, r: 5)
  end

  # The question alias is a DERIVED rank (opened_at, id) over the whole quest,
  # so a line's Q number is not the test's to pin — its SHAPE is.
  def map_line(count, rows)
    body = rows.map do |seq, u, r, mass|
      "Q\\d+ \\(K#{seq}\\) question #{seq} \\(u#{u} r#{r} mass#{mass}\\) \\[map root\\]"
    end.join("; ")
    Regexp.new("MAP \\(unfiled, #{count}\\): #{body}")
  end

  def needs_line(seq, need)
    Regexp.new("SETTLE QUEUE \\(1 owed\\): NEEDS: Q\\d+ \\(K#{seq}\\) #{need} " \
               "\\(beside ch\\.1 \"the chapter\", root\\)")
  end

  def test_the_settle_prompt_lists_the_unfiled_map_beside_the_queue
    plant
    text = instructions

    queue_at = text =~ /SETTLE QUEUE \(1 owed\): NEEDS: Q\d+ \(K2\) question 2 \(beside ch\.1 "the chapter", root\)/
    refute_nil queue_at, "the queue's needs side is the landed line — the FILED need only"
    claims_at = text.index("SETTLE QUEUE CLAIMS: none open")
    refute_nil claims_at
    map_at = text =~ map_line(2, [[3, 5, 5, 25], [1, 3, 3, 9]])
    refute_nil map_at, "the unfiled map, mass order, its own line with its honest count"
    assert_operator queue_at, :<, claims_at, "the queue keeps its landed order"
    assert_operator claims_at, :<, map_at, "the map sits beside the queue, after it"
    assert_match(/#{map_line(2, [[3, 5, 5, 25], [1, 3, 3, 9]]).source}\z/, text,
                 "the MAP line is the boundary state's last line")
  end

  def test_none_unfiled_when_every_open_question_is_filed
    need(seq: 2, u: 3, r: 4, position: 1)

    text = instructions
    assert_includes text, "MAP (unfiled, 0): none unfiled", "never silence"
    refute_includes text, "(+"
  end

  def test_the_map_line_caps_with_the_honest_overflow
    plant
    conn[:tool_config].where(key: "ui.listing_cap.frontier").update(num_value: 1)

    text = instructions
    assert_match(/#{map_line(2, [[3, 5, 5, 25]]).source}; \(\+1 more\)/, text,
                 "the same cap as the queue, the count uncapped, the honest overflow")
  end

  def test_the_guard_counts_only_the_filed_needs
    plant
    values = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest_row, phase: nil, config: config,
      session_id: SecureRandom.uuid, watcher: nil
    )

    assert_equal 1, values.value("v_settle_queue"),
                 "two unfiled questions owe nothing — they become owed when filed"
    assert_equal 1, Kquest::Queries::SettleQueue.new(conn: conn).count(quest_id: @quest_id)
    assert_equal 2, Kquest::Queries::SettleQueue.new(conn: conn)
                                  .unfiled(quest_id: @quest_id, cap: 50).fetch(:count)
  end

  def test_a_filed_question_is_owed_and_leaves_the_map
    plant
    chapter_id = conn[:chapters].where(quest_id: @quest_id, position: 1).first[:id]
    conn[:frontier_entries].where(quest_id: @quest_id, chapter_id: nil)
                           .update(chapter_id: chapter_id, chapter_set_by: "model")

    text = instructions
    assert_includes text, "MAP (unfiled, 0): none unfiled", "filing is the promotion: the map shrinks"
    assert_includes text, "SETTLE QUEUE (3 owed): NEEDS: "
  end

  def test_no_other_kind_carries_the_map_line
    plant

    %w[explore survey decompose synthesis descent descent-drain verification].each do |kind|
      refute_includes instructions(kind), "MAP (unfiled", "#{kind}: zero-delta — settle's line alone"
    end
    corroborate = instructions("corroborate")
    refute_includes corroborate, "MAP (unfiled", "corroborate: zero-delta — settle's line alone"
    refute_includes corroborate.lines.map(&:chomp).reject { |l| l.start_with?("TASK:") }.join("\n"),
                 "unfiled", "corroborate's boundary state reads the queue, never the map"
    assert_match(needs_line(2, "question 2"), corroborate,
                 "corroborate's own queue listing is untouched")
  end
end

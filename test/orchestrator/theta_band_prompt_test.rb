# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE ROUND'S SHAPE IS THE BAND'S (I47 `theta-replaces-mode`; BRIEF §6 L5/L10,
# §4.2; AC8/AC9). The seeded instruments are band-parameterised, and the
# shape reaches them at the ONE load site through a CLOSED placeholder
# vocabulary — `%{theta}`, `%{fan_out}`, `%{effort}`, `%{order}` — substituted
# from the ONE band table. Anything else is a TEACHING REFUSAL, never a silent
# `format` no-op; a literal `%` in a future text is caught the same way. The
# composed prompt therefore reads the resolved band: "up to 1 / 2 / 4
# direction(s)" for depth / balanced / breadth, with that band's effort word
# and traverse order. The boundary state NAMES the shape for every kind, and a
# chapter whose own θ differs from the quest's is named too (an override is a
# visible disposition, never an invisible column).
class ThetaBandPromptTest < Minitest::Test
  KINDS = %w[decompose frontier-build descent synthesis verification descent-drain
             settle corroborate explore survey].freeze

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @stderr = StringIO.new
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: @stderr
    )
    seed_rows
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def quest_row = conn[:quests].where(id: @quest_id).first

  def read_config = @runner.send(:read_config, quest_row)

  # The config tables are swept by the shared cleanup (the standing law):
  # re-heal the rows through the seeds file itself.
  def seed_rows
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def plant(kind, at: Time.now - 300)
    conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: kind, round_no: 1,
                         attempt_no: 1, state: "complete", started_at: at, ended_at: at + 60,
                         created_at: at)
  end

  def instructions(phase_id)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: quest_row, phase: conn[:phases].where(id: phase_id).first,
      session: {id: SecureRandom.uuid, user_id: @user_id, quest_id: @quest_id,
                phase_id: phase_id, model: "test-model"},
      config: read_config
    ).assemble_context(0).fetch(:instructions)
  end

  def chapter(position: 1, title: nil, theta: nil, set_by: nil, reason: nil)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: title || "chapter #{position}", state: "active", source: "test",
                           theta: theta, theta_set_by: set_by, theta_reason: reason)
    conn[:chapters].where(quest_id: @quest_id, position: position).first[:id]
  end

  # ── the fan-out, the effort and the order are the band's ──────────────

  def test_the_decompose_prompt_reads_the_resolved_fan_out_effort_and_order
    {"depth" => [1, "full", "DFS"],
     "balanced" => [2, "full", "mixed"],
     "breadth" => [4, "light", "BFS"]}.each do |theta, (fan_out, effort, order)|
      conn[:quests].where(id: @quest_id).update(theta: theta)
      conn[:phases].where(quest_id: @quest_id).delete
      text = instructions(plant("decompose"))

      refute_includes text, "ONE OR TWO directions", "#{theta}: the hard-coded breadth setting is gone"
      assert_includes text, "work up to #{fan_out} direction(s)", "#{theta}: the fan-out is the band's ceiling"
      assert_includes text, "θ band is #{theta} (#{effort} effort per direction, #{order}",
                      "#{theta}: the band sentence names θ, effort and order"
    end
  end

  def test_every_band_s_own_task_text_names_its_effort_and_order
    {"settle" => ["balanced", "full", "mixed"],
     "corroborate" => ["depth", "full", "DFS"],
     "explore" => ["breadth", "light", "BFS"],
     "survey" => ["depth", "full", "DFS"]}.each do |kind, (theta, effort, order)|
      conn[:quests].where(id: @quest_id).update(theta: theta)
      conn[:phases].where(quest_id: @quest_id).delete
      text = instructions(plant(kind))

      assert_includes text, "#{effort} effort", "#{kind}: the effort word comes from the band table"
      assert_includes text, order, "#{kind}: the traverse order comes from the band table"
      refute_includes text, "(report mode)", "#{kind}: the retired mode noun is gone"
      refute_includes text, "(depth mode)"
      refute_includes text, "(breadth mode)"
      refute_includes text, "(library mode)"
    end
  end

  def test_the_preamble_is_band_parameterised
    conn[:phases].where(quest_id: @quest_id).delete
    text = instructions(plant("decompose"))
    assert_includes text, "In the balanced band the queue is the skeleton's owed set"
    assert_includes text, "The depth band adds the LINES"
    assert_includes text, "In the breadth band the queue is the map's posed-but-untouched questions"
    assert_includes text, "the churn band's territory"
    refute_includes text, "In report and depth mode"
    refute_includes text, "in library mode"
  end

  # ── the closed placeholder vocabulary ─────────────────────────────────

  def with_text(key, value)
    conn[:tool_config].where(key: key).update(text_value: value)
  end

  def band_text_of(kind)
    conn[:phases].where(quest_id: @quest_id).delete
    instructions(plant(kind))
  end

  def test_a_placeholder_outside_the_closed_four_is_a_teaching_refusal
    with_text("phase_task_text.settle", "THE QUESTION — read %{bogus} and go.")
    err = assert_raises(Kquest::Engine::Error) { band_text_of("settle") }
    assert_includes err.message, "%{bogus}"
    %w[theta fan_out effort order].each { |p| assert_includes err.message, "%{#{p}}", "names #{p}" }
  ensure
    seed_rows
  end

  def test_a_literal_percent_is_refused_with_the_escaping_rule
    with_text("phase_task_text.settle", "THE QUESTION — cover 50% of the field.")
    err = assert_raises(Kquest::Engine::Error) { band_text_of("settle") }
    assert_includes err.message, "literal percent is written '%%'"
    assert_includes err.message, "%{fan_out}"
  ensure
    seed_rows
  end

  # ── the boundary state names the shape, for every kind ────────────────

  def test_every_kind_carries_the_theta_line
    conn[:quests].where(id: @quest_id).update(theta: "breadth", stop: "churn")
    KINDS.each do |kind|
      conn[:phases].where(quest_id: @quest_id).delete
      text = instructions(plant(kind))
      line = text.lines.find { |l| l.start_with?("THETA: ") }
      refute_nil line, "#{kind}: the boundary state names the round's shape"
      assert_includes line, "theta=breadth band=explore effort=light fan-out=4"
      assert_includes line, "order=BFS (level-wise: siblings before descendants)"
      assert_includes line, "stop=churn"
    end
  end

  def test_a_chapter_override_is_named_with_its_provenance_and_band_cell
    conn[:quests].where(id: @quest_id).update(theta: "balanced")
    chapter(position: 1, title: "the wide chapter", theta: "breadth", set_by: "operator",
            reason: "its uncertainty is high")
    chapter(position: 2, title: "the inherited chapter")
    text = instructions(plant("settle"))

    assert_includes text, "THETA: theta=balanced band=settle effort=full fan-out=2"
    overrides = text.lines.select { |l| l.start_with?("THETA OVERRIDES: ") }
    assert_equal 1, overrides.size, "only the overridden chapter is named"
    line = overrides.first
    assert_includes line, 'ch.1 "the wide chapter" theta=breadth set_by=operator'
    assert_includes line, 'reason="its uncertainty is high"'
    assert_includes line, "band=explore effort=light fan-out=4"
    refute_includes overrides.join, "the inherited chapter", "an inherited chapter is not an override"
  end

  def test_the_chapters_block_marks_each_chapter_with_its_resolved_theta
    conn[:quests].where(id: @quest_id).update(theta: "depth")
    chapter(position: 1, title: "the deep one")
    chapter(position: 2, title: "the wide one", theta: "breadth", set_by: "model",
            reason: "fan out here")
    text = instructions(plant("settle"))

    assert_includes text, "CHAPTER 1 — \"the deep one\" [theta=depth]"
    assert_includes text, "CHAPTER 2 — \"the wide one\" [theta=breadth]"
    assert_includes text, "THETA: theta=depth band=corroborate effort=full fan-out=1"
  end

  def test_removing_an_override_drops_the_override_line
    conn[:quests].where(id: @quest_id).update(theta: "balanced")
    id = chapter(position: 1, theta: "depth", set_by: "operator", reason: "deep for now")
    refute_empty instructions(plant("settle")).lines.select { |l| l.start_with?("THETA OVERRIDES: ") }

    conn[:chapters].where(id: id).update(theta: nil, theta_set_by: nil, theta_reason: nil)
    conn[:phases].where(quest_id: @quest_id).delete
    assert_empty instructions(plant("settle")).lines.select { |l| l.start_with?("THETA OVERRIDES: ") },
                 "back to the quest's band — the override line is gone, nothing was stored"
  end

  # ── the instrumentation is seeded data, and the census reads it ───────

  def test_the_seeded_instruments_carry_the_closed_placeholders
    decompose = PHASE_TASK_TEXTS.fetch("phase_task_text.decompose").fetch(1)
    %w[theta fan_out effort order].each do |name|
      assert_includes decompose, "%{#{name}}", "the decompose text carries %{#{name}}"
    end
    {"settle" => "balanced", "corroborate" => "depth", "explore" => "breadth",
     "survey" => "map"}.each do |kind, band|
      body = PHASE_TASK_TEXTS.fetch("phase_task_text.#{kind}").fetch(1)
      assert_includes body, "(the #{band} band", "#{kind}: the opening names its band"
      assert_includes body, "%{effort}"
      assert_includes body, "%{order}"
      refute_includes body, "done (budget)", "#{kind}: the retired terminus is gone from the body"
    end
    refute_includes PHASE_TASK_TEXTS.fetch("phase_task_text.survey").fetch(1), "DECLARED TERMINUS"
  end
end

Minitest.after_run { puts "THETA_PROMPT_OK" }

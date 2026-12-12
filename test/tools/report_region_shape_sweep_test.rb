# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/proposal_fixtures"

# R12 — THE RAW-CLASS SWEEP (the third repair; the driver's ruling: close the
# CLASS, not the instance). Every string parameter of the section writer and
# the binder (section, deliverable, working, key, version) × eight raw shapes
# (a number, an array of strings, a JSON object, "", explicit nil, an unknown
# uuid, a chain member's uuid, a chapter's position) — every cell driven
# through the REAL ToolHarness against one prepared quest. Per cell the law:
# a SUCCESS or an in-band census refusal (audited ok=false with a census
# class) — NEVER the TOOL-FAILURE backstop, NEVER a raw exception class in
# the audit, and never a second row (a twin identity) or a partial write.
# (`key` is the stage-key form the frozen unplaced reply names — in the
# landed shape it rides `section`; the cell proves a stale/extra argument
# never escapes raw either.)
class ReportRegionShapeSweepTest < Minitest::Test
  include ToolRig

  VALUES = {
    integer: 12345,
    array: ["para one", "para two"],
    hash: {"topic" => "the object"},
    blank: "",
    nil_value: nil,
    unknown_uuid: "00000000-0000-0000-0000-000000000000",
    member_uuid: :member_uuid,
    chapter_position: "2"
  }.freeze
  PARAMS = %i[section deliverable working key version].freeze
  TOOLS = %i[report_draft report_bind].freeze

  def setup
    mint
    # The session's own phase must be synthesis (the guard runs on every
    # write), the session live (the write guard), the harness REAL.
    conn[:phases].where(id: @session[:phase_id]).update(kind: "synthesis")
    supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    guard = supervisor.write_guard_for(@session)
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config, write_guard: guard)
    # The prepared quest: chapter 1 with a TWO-question chain (the head is a
    # MEMBER, the child the SURVIVOR at address 1.1) and chapter 2 with its
    # own filed question (its chapter cell answers the position "2").
    chapter = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                       position: 1, title: "the scope")
    @member = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                        phase_id: @session[:phase_id], need: "the head question",
                                        chapter_id: chapter)
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                              phase_id: @session[:phase_id], need: "the survivor need",
                              parent_id: @member, expansion_kind: "refinement",
                              expansion_set_by: "model", expansion_reason: "the chain's child")
    chapter2 = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                        position: 2, title: "the method")
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                              phase_id: @session[:phase_id], need: "the method question",
                              chapter_id: chapter2)
    mint_source(snapshot: "a", added_at: Time.now - 60)
  end

  def teardown
    super
    Kquest::Engine::SessionSupervisor.registry_clear
  end

  def drafts = conn[:section_drafts].where(quest_id: @quest_id)

  # The matrix: 2 tools × 5 params × 8 values = 80 cells, fixed order.
  def test_report_draft_never_escapes_raw_on_any_cell_of_the_matrix
    outcomes = sweep("report_draft")
    assert_never_raw_outcomes(*outcomes)
  end

  def test_report_bind_never_escapes_raw_on_any_cell_of_the_matrix
    # ONE clean draft first: the first bind cell then proves a FULL mint
    # (compose, citations, version row) with raw values riding the args —
    # the binder reads none of them (`version=` is ignored) — and the
    # remaining cells read the in-band VERSION-STANDING (v1 stands; I65
    # §S2.5 §G6 re-aim: the accepted set is what binds — the sweep prose
    # plants an ACCEPT first, and the accepted row reads `accepted` after the
    # mint (the reader's precedence), so the re-bind reads the CURRENT
    # standing's frozen line, never nothing-to-bind)
    call("report_draft", section: "1.1", deliverable: "the sweep prose")
    conn[:section_drafts].where(quest_id: @quest_id).update(accepted_at: Time.now)
    outcomes = sweep("report_bind")
    assert_never_raw_outcomes(*outcomes)
    assert_equal 1, conn[:report_versions].where(quest_id: @quest_id).count,
                 "the whole matrix minted exactly ONE version — never a second row"
  end

  # The cell args: each param driven with the MINIMAL other arguments (a
  # Hash region must be the call's ONLY region so the frozen empty-draft
  # reads truthfully); `key`/`version` ride a valid placed write.
  def sweep(tool)
    outcomes = []
    PARAMS.each do |param|
      VALUES.each do |shape, raw|
        value = shape == :member_uuid ? @member.to_s : raw
        assert_cell(tool, param, shape, value, **cell_args(tool, param, value))
        outcomes << outcome_of(tool)
      end
    end
    assert_equal PARAMS.size * VALUES.size, outcomes.size, "every cell of the matrix ran"
    outcomes
  end

  def cell_args(tool, param, value)
    if tool == "report_bind"
      {param => value}
    else
      case param
      when :section then {section: value, deliverable: "the sweep prose"}
      when :deliverable then {section: "1.1", deliverable: value}
      when :working then {section: "1.1", working: value}
      else {section: "1.1", deliverable: "the sweep prose", param => value}
      end
    end
  end

  def call(tool, **args)
    Sync do
      @harness.invoke(Kquest::Tools.build(tool, conn: conn, session: @session,
                                          ledger: nil, config: default_config, runner: nil),
                      audit_name: tool, **args)
    end
  end

  def outcome_of(tool)
    conn[:tool_calls].where(user_id: @user_id, tool: tool).order(Sequel.desc(:seq)).first
  end

  # THE CELL LAW: a SUCCESS (audit ok=true) or an in-band census refusal
  # (audit ok=false, a class that is neither a raw exception nor a :: path);
  # NEVER the TOOL-FAILURE backstop; a refusal writes NOTHING; no call ever
  # mints a second row for one identity.
  def assert_cell(tool, param, shape, value, **args)
    before = drafts.count
    outcome = call(tool, **args)
    audit = outcome_of(tool)
    where = "#{tool} #{param}=#{shape}(#{value.inspect[0, 40]})"

    refute outcome.is_a?(Hash) && outcome[:error].to_s.start_with?("REFUSAL: TOOL-FAILURE:"),
           "#{where} hit the TOOL-FAILURE backstop: #{outcome.inspect}"
    if outcome.is_a?(Hash) && outcome.key?(:error)
      klass = audit[:error_class].to_s
      refute raw_exception_class?(klass),
             "#{where} refused with the RAW exception class #{klass.inspect}"
      refute klass.include?("::"), "#{where} refused with the :: path class #{klass.inspect}"
      assert_equal false, audit[:ok], "#{where} a refusal is audited ok=false"
      assert_equal before, drafts.count, "#{where} a refusal writes NOTHING (L9)"
    else
      assert audit[:ok], "#{where} expected a SUCCESS — got: #{outcome.inspect}"
      delta = drafts.count - before
      assert delta <= 1, "#{where} wrote more than one row (delta #{delta})"
    end
    %i[section_question_id section_chapter_id stage_key].each do |col|
      ids = drafts.to_a.filter_map { |r| r[col] }
      assert_equal ids.uniq, ids, "#{where} minted a SECOND row for one #{col}"
    end
  end
end

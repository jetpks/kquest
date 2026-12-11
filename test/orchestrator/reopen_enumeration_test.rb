# frozen_string_literal: true

require "json"
require_relative "../test_helper"
require_relative "../support/tool_rig"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/queries/section_reopen"
require_relative "../../lib/kquest/queries/stale_standing"

# THE (35) ENUMERATION (I65 `ladder-assembly`, AC8; Specification §S2.6):
# every SOURCE of a level defect — A a chapter round's named entry, B a
# report round's named entry, C the level's mechanical arm (machine-raised,
# the mint's own `run_mechanical_arm!`) — × every STATE of the named
# section, each cell proven and PRINTED as `CELL <source> × <state> ->
# <outcome>`. The R6b cell (accepted, bound in the STANDING version) prints
# BOTH stale readings: `v_stale_standing` = 0 AT the re-open instant (R6's
# single update clears accepted_at AND bound_version_id — no row-level
# measure sees the artifact's old bytes) and = 1 FROM THE RE-ACCEPT ON (the
# ONE home `Queries::StaleStanding`), which routes report-bind at the
# report round's accept. The six cells where the mechanical arm is not
# armed print NOT ARMED. The order-bearing cells walk the REAL boundary.
class ReopenEnumerationTest < Minitest::Test
  non_transactional! "36 cells, each its own tenancy; cleanup by user in teardown"
  include ToolRig

  $cell_lines = []

  SOURCES = %w[chapter-named report-named mechanical-arm].freeze
  STATES = %w[
    accepted-unbound accepted-bound-older-version accepted-bound-standing-version
    already-re-opened drafted-unaccepted undrafted unplaced escalated
    another-chapter-accepted two-named-sections mixed-named-and-un-named
    draft-moved-after-the-arm-read
  ].freeze

  def setup
    @runner = Kquest::Orchestrator::PhaseRunner.new(
      conn: conn, supervisor: Kquest::Engine::SessionSupervisor.new(conn: conn),
      publisher: nil, stderr: StringIO.new
    )
    @all_users = []
  end

  def teardown
    @all_users.each do |uid|
      assert_never_raw_audit(conn[:tool_calls].where(user_id: uid, ok: false).to_a)
      OrchestratorFixtures.cleanup(conn, user_id: uid)
    end
    Kquest::Engine::SessionSupervisor.registry_clear
  end

  # ── the per-cell rig (a FRESH tenancy per cell — the levels rig's mint) ──

  def fresh_cell
    mint
    @all_users << @user_id
    @supervisor = Kquest::Engine::SessionSupervisor.new(conn: conn)
    @supervisor.live_sessions.add(@session.fetch(:id))
    ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: @session)
    config = Kquest::Engine::DEFAULT_CONFIG.transform_values { |v| {value: v, mode: "advisory"} }
    @harness = Kquest::Engine::ToolHarness.new(conn: conn, session: @session, ledger: ledger,
                                               config: config,
                                               write_guard: @supervisor.write_guard_for(@session))
  end

  # Chapter `position` with the given question needs — addresses follow the
  # outline's positional law (chapter position + the 1-based rank).
  def chapter_with_questions(position, needs)
    ch = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                                title: "chapter #{position}", state: "active", source: "enum")
    needs.each_with_index.map do |need, i|
      conn[:frontier_entries].insert(
        user_id: @user_id, quest_id: @quest_id, need: need, uncertainty: 3, relevance: 3,
        state: "open", spawned_by_phase_id: @session.fetch(:phase_id), chapter_id: ch,
        chapter_set_by: "model", opened_at: Time.now - (100 - i)
      )
    end
  end

  def draft_row(question_id, deliverable, accepted: false, bound_version: nil)
    id = conn[:section_drafts].insert(
      user_id: @user_id, quest_id: @quest_id, section_question_id: question_id,
      deliverable: deliverable, revision: 1, accepted_at: accepted ? Time.now : nil,
      bound_version_id: bound_version
    )
    conn[:section_drafts].where(id: id).first
  end

  # The report_versions row (the loop fixture's shape); standing as asked.
  # The FK is composite on (synthesis_phase_id, quest_id, kind) — the row is
  # minted its own real synthesis phase.
  def plant_version!(standing:)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis",
                                    round_no: conn[:phases].where(quest_id: @quest_id,
                                                                  kind: "synthesis").count + 1,
                                    attempt_no: 1, state: "complete",
                                    started_at: Time.now - 40, ended_at: Time.now - 30,
                                    created_at: Time.now - 40)
    session_id = conn[:sessions].insert(
      user_id: @user_id, quest_id: @quest_id, phase_id: phase_id, mode: "autonomous",
      driver: "orchestrator", model: "enum-model",
      transcript_blob_key: "sessions/#{SecureRandom.uuid}/transcript.jsonl",
      started_at: Time.now - 30
    )
    handle = IdentityFixtures.handle(:report)
    seq = (conn[:report_versions].where(quest_id: @quest_id).max(:version_seq) || 0) + 1
    conn[:report_versions].insert(
      id: handle, user_id: @user_id, quest_id: @quest_id, version_seq: seq,
      standing: standing, synthesis_phase_id: phase_id, synthesis_phase_kind: "synthesis",
      created_session_id: session_id, model: "enum-model",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: @quest_id,
                                               report_handle: handle, version_seq: seq),
      body_sha256: Digest::SHA256.hexdigest("the body #{seq}"),
      quest_fingerprint: Digest::SHA256.hexdigest("fingerprint #{seq}"),
      bound_at: standing ? Time.now : nil,
      binding_pass: standing ? "enum-fixture" : nil
    )
  end

  # The ESCALATED shape (the reader's own law): an open defect on the draft's
  # current revision AND the section's defect rounds at the cap.
  def plant_escalated!(row, address)
    conn[:section_defects].insert(
      user_id: @user_id, quest_id: @quest_id, section_draft_id: row[:id],
      draft_revision: row[:revision], kind: "prose", text: "the escalated defect",
      raised_by_phase_id: @session.fetch(:phase_id), raised_by: "model"
    )
    3.times do
      pid = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "verification",
                                 round_no: conn[:phases].where(quest_id: @quest_id,
                                                               kind: "verification")
                                                          .count + 1,
                                 attempt_no: 1, state: "complete",
                                 started_at: Time.now - 30, ended_at: Time.now - 20,
                                 created_at: Time.now - 30)
      conn[:phases].where(id: pid).update(
        result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
          "section" => address, "verdict" => "defects", "verdict_section" => address
        }))
      )
    end
  end

  # The already-re-opened shape: the ONE write the landed tool uses, applied
  # to an accepted row (the cell plants history the way the loop leaves it).
  def plant_already_reopened!(row)
    Kquest::Queries::SectionReopen.call(
      conn: conn, user_id: @user_id, quest_id: @quest_id, phase_id: @session.fetch(:phase_id),
      row: row, entries: [{kind: "consistency", text: "the earlier defect"}]
    )
  end

  # The level round's carrier (the mint's exact shape) on the cell's session
  # phase; the MECHANICAL findings ride `run_mechanical_arm!` — the mint's
  # own arm, machine-raised rows and the carrier's merged `section:` entries.
  def level_carrier!(level:, chapter:, assembled:, with_arm_on: [])
    round = conn[:phases].where(quest_id: @quest_id, kind: "verification").count + 1
    conn[:phases].where(id: @session.fetch(:phase_id))
                 .update(kind: "verification", round_no: round, state: "complete",
                         started_at: Time.now - 10, ended_at: Time.now - 5)
    mechanical = with_arm_on.flat_map do |address|
      armed = assembled.find { |a| (a[:address] || a["address"]) == address }
      row = conn[:section_drafts].where(quest_id: @quest_id)
                                 .where(id: armed[:draft_row_id] || armed.fetch("draft_row_id")).first
      @runner.send(:run_mechanical_arm!, row, @session.fetch(:phase_id))
             .map { |d| d.merge("section" => address) }
    end
    conn[:phases].where(id: @session.fetch(:phase_id)).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => {
        level: level, chapter: chapter, assembled: assembled, mechanical: mechanical
      }))
    )
    conn[:phases].where(id: @session.fetch(:phase_id)).first
  end

  def assembled_of(rows)
    rows.map do |r|
      q = conn[:frontier_entries].where(id: r[:section_question_id]).first
      {address: address_of(q), draft_row_id: r[:id], draft_revision: r[:revision],
       title: q[:need]}
    end
  end

  def address_of(question)
    chapter_position = conn[:chapters].where(id: question[:chapter_id]).get(:position)
    rank = conn[:frontier_entries].where(chapter_id: question[:chapter_id], state: "open")
                                  .order(:opened_at).to_a.index { |q| q[:id] == question[:id] }
    "#{chapter_position}.#{rank + 1}"
  end

  def invoke_defects(level, defects)
    Sync do
      @harness.invoke(build_tool("section_review"), audit_name: "section_review",
                      level: level, verdict: "defects", defects: defects)
    end
  end

  def refusal_class(outcome)
    outcome[:error][/\AREFUSAL: ([A-Z-]+):/, 1]
  end

  def reopened?(row_id)
    row = conn[:section_drafts].where(id: row_id).first
    row[:accepted_at].nil? && row[:bound_version_id].nil?
  end

  def open_machine_rows(row_id)
    conn[:section_defects].where(section_draft_id: row_id, resolved_at: nil, raised_by: "machine")
                          .order(:created_at, :id).to_a
  end

  # The REAL boundary over the completed phase — [verdict, exit, newest].
  def run_boundary!(quest_id, phase_id)
    quest = conn[:quests].where(id: quest_id).first
    config = {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
              process: quest.fetch(:process_config) || {}, model_config: {},
              stop_rules: Kquest::Routing::StopRules.rows}
    verdict = @runner.evaluate_boundary(quest: quest, phase: conn[:phases].where(id: phase_id).first,
                                        config: config, event: "phase_complete")
    newest = conn[:phases].where(quest_id: quest_id)
                          .order(Sequel.desc(:created_at), Sequel.desc(:id)).first
    state_text = conn[:phases].where(id: newest[:id]).get(Sequel.lit("result::text"))
    [verdict, newest,
     state_text && JSON.parse(state_text)["section_review"] || {}]
  end

  def boundary_exit(quest_id, phase_id)
    quest = conn[:quests].where(id: quest_id).first
    config = {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
              process: quest.fetch(:process_config) || {}, model_config: {},
              stop_rules: Kquest::Routing::StopRules.rows}
    read = @runner.send(:boundary_read, quest: quest, phase: conn[:phases].where(id: phase_id).first,
                        config: config, event: "phase_complete", session_id: nil)
    matched = Kquest::Routing::Decider.table_only(read.fetch(:state)).rule
    matched ? matched.exit : "NO ROW"
  end

  def complete_phase!(phase_id)
    conn[:phases].where(id: phase_id).update(state: "complete")
  end

  def newest_note(quest_id)
    conn[:quest_lifecycle_events].where(quest_id: quest_id)
                                 .order(Sequel.desc(:occurred_at)).first&.fetch(:note)
  end

  # The SERVICE ORDER (R1) after a mixed/named verdict has re-opened its
  # section: the named loop FIRST (the level-reopen mint's scoped revise),
  # then the recheck's accept, then the un-served un-named list's redraft,
  # then the level round re-runs. Returns the observed step labels.
  def walk_service_chain(quest_id, level_phase_id, named_address, un_named_count)
    steps = []
    complete_phase!(level_phase_id)
    verdict, minted, state = run_boundary!(quest_id, level_phase_id)
    exit_label = boundary_exit(quest_id, level_phase_id)
    steps << (exit_label == "level-reopen" && state["section"] == named_address &&
              state["reopened_by"].is_a?(Hash) ? "named-loop-first" : exit_label)
    assert steps.last == "named-loop-first",
           "the named loop runs FIRST (the level-reopen mint), got #{steps.last.inspect}"

    # the revise lands a new revision; the recheck supersedes the list
    row_id = state.fetch("draft_row_id")
    conn[:section_drafts].where(id: row_id)
                         .update(revision: 2, deliverable: "the revised prose of #{named_address}.",
                                 updated_at: Time.now)
    complete_phase!(minted.fetch(:id))
    recheck_exit = boundary_exit(quest_id, minted.fetch(:id))
    _, recheck, recheck_state = run_boundary!(quest_id, minted.fetch(:id))
    steps << (recheck_exit == "section-review-recheck" && recheck_state["section"] == named_address ? "recheck" : recheck_exit)
    assert steps.last == "recheck", "the revise's recheck follows, got #{steps.last.inspect}"

    # the recheck's accept (the accept arm's own write, planted byte-for-byte)
    conn[:section_drafts].where(id: row_id).update(accepted_at: Sequel.lit("now()"))
    recheck_state["verdicts"] = (recheck_state["verdicts"] || {}).merge(named_address => "accept")
    recheck_state["verdict"] = "accept"
    recheck_state["verdict_section"] = named_address
    conn[:phases].where(id: recheck.fetch(:id)).update(
      result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                         JSON.generate("section_review" => recheck_state))
    )
    complete_phase!(recheck.fetch(:id))
    redraft_exit = boundary_exit(quest_id, recheck.fetch(:id))
    _, redraft, redraft_state = run_boundary!(quest_id, recheck.fetch(:id))
    steps << (redraft_exit == "section-review-return" &&
              redraft_state["level_defects"].is_a?(Array) &&
              redraft_state["level_defects"].size == un_named_count ? "redraft" : redraft_exit)
    assert steps.last == "redraft",
           "the un-served un-named list's redraft follows the loop, got #{steps.last.inspect} " \
           "(state: #{redraft_state.inspect})"

    # the redraft completes; a LEVEL round re-runs (the stamp law's own
    # terminus pick — the accepted set changed, so the chapter re-runs)
    complete_phase!(redraft.fetch(:id))
    rerun_exit = boundary_exit(quest_id, redraft.fetch(:id))
    _, rerun, rerun_state = run_boundary!(quest_id, redraft.fetch(:id))
    steps << (%w[chapter report].include?(rerun_state["level"]) &&
              rerun[:id] > redraft.fetch(:id) ? "level-re-runs" : rerun_exit)
    assert steps.last == "level-re-runs",
           "the level round re-runs after the service, got #{steps.last.inspect}"
    steps
  end

  # ── I65-R12: the bare level clause is truthy — and ONLY it ──────────

  # (a) the evaluator's unit truth: the bare clause over a string-valued
  # slot is truthy iff the string is non-blank; a section-scoped round (no
  # level on its carrier) is falsy, exactly as the lane's own comment
  # (LADDER_LEVEL_LITERALS) states.
  def test_the_bare_level_clause_is_truthy_per_r12
    # the RULES' OWN predicates over a literal State (the guard mini-language is
    # gone; rule 89 carries the bare clause compiled under the landed semantics)
    level89 = Kquest::Routing::RULES.find { |r| r.ordinal == 89 }
    assert_equal "section_review_level AND section_review_verdict = defects", level89.guard
    base = Kquest::Routing::Literals.base_state(section_review_verdict: "defects",
                                                v_sections_to_revise: 2)
    assert level89.predicate.call(base.with(section_review_level: "chapter")),
           "the bare level clause over a set carrier is truthy (R12)"
    [nil, "", "  "].each do |level|
      refute level89.predicate.call(base.with(section_review_level: level)),
             "a blank/nil carrier stays falsy (level #{level.inspect})"
    end
    # the report level is equally truthy — the rows both levels share
    assert level89.predicate.call(base.with(section_review_level: "report")),
           "the report level rides the same three rows"
    # the parse law: rule 87's `= defects` arm refuses an accept
    level87 = Kquest::Routing::RULES.find { |r| r.ordinal == 87 }
    refute level87.predicate.call(base.with(section_review_level: "chapter",
                                             section_review_verdict: "accept")),
           "rule 87's `= defects` arm refuses an accept verdict"
  end

  # (b) THE TABLE AUDIT as a test: every bare identifier in the seeded
  # table, resolved at a REAL boundary world, is TrueClass/FalseClass or a
  # Numeric — `section_review_level` is the table's ONLY string-valued bare
  # clause, so R12's widening provably touches only the three defect-side
  # rows.
  def test_every_bare_guard_identifier_but_the_level_is_boolean_or_numeric
    fresh_cell
    ch1 = chapter_with_questions(1, ["question one", "question two"])
    row = draft_row(ch1[0], "the accepted prose of 1.1.", accepted: true)
    level_carrier!(level: "chapter", chapter: "1", assembled: assembled_of([row]))

    bare = Kquest::Routing::RULES.map(&:guard).flat_map do |guard|
      next [] if guard.nil? || guard.strip.empty? || guard.strip == "none"

      guard.split(/\s+AND\s+|\s+OR\s+/)
           .map { |c| c.sub(/\s+over\s+\S+\z/, "").strip }
           .select { |c| c.match?(/\A[a-zA-Z_][a-zA-Z0-9_.]*\z/) }
    end.uniq.sort
    assert_includes bare, "section_review_level", "the audit sees the level clause"

    quest = conn[:quests].where(id: @quest_id).first
    values = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: quest, phase: conn[:phases].where(id: @session.fetch(:phase_id)).first,
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: {}, model_config: {},
               stop_rules: Kquest::Routing::StopRules.rows},
      session_id: nil, watcher: nil
    )
    resolved = bare.to_h { |id| [id, values.value(id)] }
    assert_equal "chapter", resolved["section_review_level"],
                 "the level clause is the table's one string-valued bare slot"
    (bare - %w[section_review_level]).each do |id|
      v = resolved[id]
      assert v.is_a?(TrueClass) || v.is_a?(FalseClass) || v.is_a?(Numeric),
             "the bare identifier #{id} resolves #{v.inspect} at a real boundary — " \
             "R12's widening must touch only the level rows"
    end
  end

  # ── the cells ───────────────────────────────────────────────────────

  # Builds ONE cell's world and returns [outcome, the named rows, the level
  # phase, the named addresses]. `invoke:` false skips the model verdict
  # (the C12 cell's subject is the arm, never the model's list).
  def build_cell(source, state, invoke: true)
    fresh_cell
    ch1 = chapter_with_questions(1, ["question one", "question two", "question three"])
    ch2 = chapter_with_questions(2, ["chapter two's question"])
    q = {:"1.1" => ch1[0], :"1.2" => ch1[1], :"1.3" => ch1[2], :"2.1" => ch2[0]}
    named = case state
            when "unplaced" then ["kq:enum-unplaced"]
            when "another-chapter-accepted" then ["2.1"]
            when "two-named-sections" then ["1.1", "1.2"]
            else ["1.1"]
            end

    rows = {}
    case state
    when "accepted-unbound", "draft-moved-after-the-arm-read"
      rows["1.1"] = draft_row(q[:"1.1"], "the accepted prose of 1.1.", accepted: true)
    when "accepted-bound-older-version"
      v = plant_version!(standing: false)
      rows["1.1"] = draft_row(q[:"1.1"], "the accepted prose of 1.1[^7].", accepted: true,
                              bound_version: v)
    when "accepted-bound-standing-version"
      rows["1.1"] = draft_row(q[:"1.1"], "the accepted prose of 1.1.", accepted: true)
      v = plant_version!(standing: true)
      conn[:section_drafts].where(id: rows["1.1"][:id]).update(bound_version_id: v)
      rows["1.1"] = conn[:section_drafts].where(id: rows["1.1"][:id]).first
    when "already-re-opened"
      rows["1.1"] = draft_row(q[:"1.1"], "the accepted prose of 1.1.", accepted: true)
      plant_already_reopened!(rows["1.1"])
      rows["1.1"] = conn[:section_drafts].where(id: rows["1.1"][:id]).first
    when "drafted-unaccepted"
      rows["1.1"] = draft_row(q[:"1.1"], "the drafted prose of 1.1.")
    when "undrafted"
      # no row
    when "unplaced"
      conn[:section_drafts].insert(user_id: @user_id, quest_id: @quest_id,
                                   stage_key: "kq:enum-unplaced",
                                   deliverable: "the unplaced prose.", revision: 1)
    when "escalated"
      rows["1.1"] = draft_row(q[:"1.1"], "the drafted prose of 1.1.")
      plant_escalated!(rows["1.1"], "1.1")
    when "another-chapter-accepted"
      rows["1.1"] = draft_row(q[:"1.1"], "the accepted prose of 1.1.", accepted: true)
      rows["2.1"] = draft_row(q[:"2.1"], "the accepted prose of 2.1.", accepted: true)
    when "two-named-sections"
      rows["1.1"] = draft_row(q[:"1.1"], "the accepted prose of 1.1.", accepted: true)
      rows["1.2"] = draft_row(q[:"1.2"], "the accepted prose of 1.2.", accepted: true)
    when "mixed-named-and-un-named"
      rows["1.1"] = draft_row(q[:"1.1"], "the accepted prose of 1.1.", accepted: true)
      rows["1.2"] = draft_row(q[:"1.2"], "the accepted prose of 1.2.", accepted: true)
    end

    defects = case state
              when "two-named-sections"
                [{kind: "consistency", text: "the two drift", section: "1.1"},
                 {kind: "intent", text: "the other drifts", section: "1.2"}]
              when "mixed-named-and-un-named"
                [{kind: "consistency", text: "the named defect", section: "1.1"},
                 {kind: "intent", text: "the un-named defect"}]
              else
                [{kind: "consistency", text: "the cell's defect", section: named.first}]
              end

    # the carrier: the accepted material this round assembles; the MECHANICAL
    # source runs the mint's own arm over the assembled rows — every
    # assembled deliverable carries an unresolvable token so the arm raises
    # its machine finding on each (C10: BOTH — two findings).
    if source == "mechanical-arm"
      rows.each_value do |r|
        next unless r[:accepted_at]

        conn[:section_drafts].where(id: r[:id])
                             .update(deliverable: "#{r[:deliverable]} But see [^7].",
                                     updated_at: Time.now)
      end
      rows = rows.to_h { |address, r| [address, conn[:section_drafts].where(id: r[:id]).first] }
    end
    accepted_rows = rows.values.select { |r| r[:accepted_at] }
    level, chapter, assembled =
      if source == "chapter-named" || source == "mechanical-arm"
        in_chapter = accepted_rows.select { |r| r[:section_question_id] &&
                                              conn[:frontier_entries]
                                                .where(id: r[:section_question_id])
                                                .get(:chapter_id) ==
                                              conn[:chapters].where(quest_id: @quest_id, position: 1).get(:id) }
        ["chapter", "1", assembled_of(in_chapter)]
      else
        ["report", nil, assembled_of(accepted_rows)]
      end
    with_arm_on = source == "mechanical-arm" ? assembled.map { |a| a[:address] || a["address"] } : []
    phase = level_carrier!(level: level, chapter: chapter, assembled: assembled,
                           with_arm_on: with_arm_on)
    if state == "draft-moved-after-the-arm-read"
      # the draft moved AFTER the level's arm read it — the carrier's armed
      # revision is stale against the row's current one
      conn[:section_drafts].where(id: rows["1.1"][:id])
                           .update(revision: 2, deliverable: "the moved prose of 1.1[^7].",
                                   updated_at: Time.now)
    end
    reply = invoke ? invoke_defects(level, defects) : nil
    [reply, rows, phase, named]
  end

  # The state's expected refusal class for the A/B sources (nil = armed).
  EXPECTED_REFUSAL = {
    "already-re-opened" => "LEVEL-SECTION-NOT-ACCEPTED",
    "drafted-unaccepted" => "LEVEL-SECTION-NOT-ACCEPTED",
    "undrafted" => "LEVEL-SECTION-NOT-ACCEPTED",
    "escalated" => "LEVEL-SECTION-NOT-ACCEPTED",
    "another-chapter-accepted" => "LEVEL-SECTION-NOT-ACCEPTED",
    "unplaced" => "SECTION-UNPLACED",
    "draft-moved-after-the-arm-read" => "SECTION-REVISED"
  }.freeze
  ARMED_STATES = %w[accepted-unbound accepted-bound-older-version
                    accepted-bound-standing-version two-named-sections
                    mixed-named-and-un-named].freeze

  def test_the_enumeration_prints_all_36_cells
    outcomes = {}
    SOURCES.each do |source|
      STATES.each do |state|
        outcomes[[source, state]] = measure_cell(source, state)
      end
    end
    # the six mechanical NOT ARMED cells (§S2.6: states 4–9)
    %w[already-re-opened drafted-unaccepted undrafted unplaced escalated
       another-chapter-accepted].each do |state|
      assert_includes outcomes[["mechanical-arm", state]], "NOT ARMED",
                      "the mechanical arm is not armed on #{state}"
    end
    # the R6b cell printed BOTH readings, three times over
    %w[chapter-named report-named mechanical-arm].each do |source|
      assert_includes outcomes[[source, "accepted-bound-standing-version"]],
                      "v_stale_standing at the re-open = 0", "the R6b first reading (#{source})"
      assert_includes outcomes[[source, "accepted-bound-standing-version"]],
                      "from the re-accept = 1", "the R6b second reading (#{source})"
    end
    # the cells emit AFTER the summary — minitest's marker bytes own the
    # run's stdout, and the gate counts the ^CELL lines deterministically
    Minitest.after_run do
      $cell_lines.each do |line|
        $stdout.puts line
        $stdout.flush
      end
    end
  end

  # ONE world per cell; the outcome is MEASURED, then printed. The cell
  # body's assertions run per cell; every cell COMMITS (the async harness
  # runs on its own pool connection — no outer transaction can shadow its
  # rows); the teardown sweeps each tenancy.
  NOT_ARMED_STATES = %w[already-re-opened drafted-unaccepted undrafted unplaced escalated
                        another-chapter-accepted].freeze

  def measure_cell(source, state)
    c12 = source == "mechanical-arm" && state == "draft-moved-after-the-arm-read"
    reply, rows, phase, named = build_cell(source, state, invoke: !c12)

    outcome_line =
      if source == "report-named" && state == "another-chapter-accepted"
        # §S2.6 row 9 B: the report round assembles EVERY accepted section —
        # another chapter's section IS armed there (unlike the chapter round)
        measure_armed_cell(source, state, reply, rows, phase, named)
      elsif source != "mechanical-arm" && EXPECTED_REFUSAL.key?(state)
        assert refusal_class(reply) == EXPECTED_REFUSAL[state],
               "#{source} × #{state}: expected #{EXPECTED_REFUSAL[state]}, got #{reply.inspect}"
        # I65 judge hold F4: the another-chapter cell pins the why BYTES —
        # the discarded expression read an accepted section of another
        # chapter as drafted-unaccepted.
        if source == "chapter-named" && state == "another-chapter-accepted"
          assert_equal Kquest::Tools::Texts.refusal("section_review", "level-section-not-accepted",
                                                    section: "2.1", title: "chapter two's question",
                                                    level: "chapter",
                                                    why: "it belongs to another chapter"),
                       reply[:error], "the why slot names ANOTHER CHAPTER (the §S1 value, F4)"
        end
        "REFUSED #{EXPECTED_REFUSAL[state]}"
      elsif source == "mechanical-arm" && NOT_ARMED_STATES.include?(state)
        # NOT ARMED, measured: the mint's arm runs over ASSEMBLED rows only —
        # a section the round did not assemble carries no machine finding.
        carrier = JSON.parse(conn[:phases].where(id: @session.fetch(:phase_id))
                                 .get(Sequel.lit("result::text")))["section_review"]
        named_cell = named.first
        found = carrier["mechanical"].any? { |d| d["section"] == named_cell }
        refute found, "#{source} × #{state}: the arm carries no finding on #{named_cell}"
        "NOT ARMED (not assembled — no machine finding names #{named_cell})"
      elsif c12
        measure_arm_rerun(rows.fetch("1.1"))
      else
        measure_armed_cell(source, state, reply, rows, phase, named)
      end
    # the line is STASHED (emitted in one block after the summary — see the
    # test's after_run hook: minitest's marker bytes own the run's stdout,
    # and the gate counts the ^CELL lines)
    $cell_lines << "CELL #{source} × #{state} -> #{outcome_line}"
    outcome_line
  end

  # C12 — the draft moved after the level's arm read it: the arm RE-RUNS at
  # the next mint — the stale machine row is superseded and no open row
  # stands at the moved-away revision.
  def measure_arm_rerun(row)
    assert_equal 1, open_machine_rows(row[:id]).size,
                 "the arm's finding stands at the armed revision"
    conn[:section_drafts].where(id: row[:id])
                         .update(revision: 2, deliverable: "the moved prose of 1.1[^7].",
                                 updated_at: Time.now)
    moved = conn[:section_drafts].where(id: row[:id]).first
    @runner.send(:run_mechanical_arm!, moved, @session.fetch(:phase_id))
    assert_empty conn[:section_defects].where(section_draft_id: row[:id], resolved_at: nil,
                                              draft_revision: 1).to_a,
                 "no open row at the moved-away revision"
    fresh = open_machine_rows(row[:id])
    assert_equal [2], fresh.map { |r| r[:draft_revision] }.uniq,
                 "the arm re-ran at the CURRENT revision"
    "the arm re-runs at the next mint (no row at the moved-away revision)"
  end

  # An ARMED cell: the verdict is accepted by the tool — the re-open lands.
  def measure_armed_cell(source, state, reply, rows, phase, named)
    assert_instance_of String, reply, "#{source} × #{state}: the verdict lands (got #{reply.inspect})"
    named.each do |address|
      row = rows.fetch(address)
      assert reopened?(row[:id]), "#{source} × #{address}: accepted_at AND bound_version_id cleared"
      after = conn[:section_drafts].where(id: row[:id]).first
      assert_equal row[:revision], after[:revision], "#{source} × #{address}: the revision kept"
      assert_equal row[:deliverable], after[:deliverable],
                   "#{source} × #{address}: the working container kept"
    end
    if source == "mechanical-arm"
      named.each do |address|
        refute_empty open_machine_rows(rows.fetch(address)[:id]),
                     "#{source} × #{address}: the machine rows stand through the re-open"
      end
    end

    case state
    when "accepted-bound-standing-version"
      standing = conn[:report_versions].where(quest_id: @quest_id, standing: true).first
      at_reopen = Kquest::Queries::StaleStanding.new(conn: conn)
                     .call(quest_id: @quest_id, standing: standing) ? 1 : 0
      assert_equal 0, at_reopen,
                   "R6b: no row-level measure sees the artifact's old bytes AT the re-open"
      conn[:section_drafts].where(id: rows.fetch("1.1")[:id]).update(accepted_at: Time.now)
      from_reaccept = Kquest::Queries::StaleStanding.new(conn: conn)
                          .call(quest_id: @quest_id, standing: standing) ? 1 : 0
      assert_equal 1, from_reaccept,
                   "R6b: the re-accepted, unbound section makes the standing version stale (arm b)"
      return "RE-OPENED (v_stale_standing at the re-open = #{at_reopen}; " \
             "from the re-accept = #{from_reaccept})"
    when "two-named-sections"
      complete_phase!(phase[:id])
      verdict, minted, mint_state = run_boundary!(@quest_id, phase[:id])
      exit_label = boundary_exit(@quest_id, phase[:id])
      if source == "chapter-named"
        assert_equal :entered, verdict,
                     "the crossing's own table row fires (exit #{exit_label.inspect}, " \
                     "newest #{minted[:kind]}:#{mint_state.inspect}, " \
                     "note #{newest_note(@quest_id).inspect})"
        assert_equal "level-reopen", exit_label, "the downward route's own row"
        assert_equal "1.1", mint_state["section"],
                     "the FIRST owed revise minted (outline order — the reader's cell order)"
        assert_instance_of Hash, mint_state["reopened_by"],
                           "the minted revise carries the re-open's provenance"
      end
      return "BOTH RE-OPENED (the first owed revise minted in outline order: 1.1)"
    when "mixed-named-and-un-named"
      steps = walk_service_chain(@quest_id, phase[:id], "1.1", 1)
      assert_equal %w[named-loop-first recheck redraft level-re-runs], steps,
                   "#{source} × #{state}: the service order is the frozen one (R1)"
      return "RE-OPENED; the loop ran first, then the redraft, then the level re-runs " \
             "(steps: #{steps.join(' → ')})"
    else
      return "RE-OPENED (staged first; accepted_at and bound_version_id cleared; " \
             "revision and container kept)"
    end
  end
end

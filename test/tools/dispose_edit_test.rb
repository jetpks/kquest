# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/proposal_fixtures"

# `dispose` and `edit` — the operator's verbs (I50 `proposal-unit`; AC4, BRIEF
# §6 L15/L20, note §2.1/§2.3).
#
# ACCEPT is the smallest write the law allows and this file proves it by
# comparing the WHOLE row: only `state` moves. REJECT deletes behind a
# tripwire. The operator's stance override survives on the two PARENT EDGES
# (a root chapter, a descent) and is REFUSED on a root-level filing, which has
# no edge for a stance to ride (`ck_frontier_expansion_provenance` is that
# law) — a refusal carrying a frozen class, never a raw CHECK. `edit` writes
# exactly the fields it names and carries no `state` and no `position` — one
# door per transition.
#
# THE ACTOR HAS TWO LAYERS (§S3.5) and both are proved: the driver gate (an
# `orchestrator` session refuses `operator-only`, writing nothing) and the
# REGISTRATION (neither name is on `BRIEFING_SURFACE` nor on the phase
# surface — I05 §8: the registration IS the restriction).
class DisposeEditTest < Minitest::Test
  include ToolRig

  def setup
    mint
    conn[:sessions].where(id: @session[:id]).update(started_at: Sequel.lit("now()"))
    @operator = ProposalFixtures.operator_session(conn, {user_id: @user_id, quest_id: @quest_id,
                                                         phase_id: @session.fetch(:phase_id)})
  end

  # The operator's tool instance — bound to the OPERATOR session row.
  def operator_tool(name)
    Kquest::Tools.build(name, conn: conn, session: @operator, ledger: nil, config: default_config)
  end

  def dispose(**args) = execute_tool(operator_tool("dispose"), **args)
  def edit(**args) = execute_tool(operator_tool("edit"), **args)

  # The agent's session is `ToolRig`'s own (`driver: "orchestrator"`).
  def agent_dispose(**args) = execute_tool(build_tool("dispose"), **args)
  def agent_edit(**args) = execute_tool(build_tool("edit"), **args)

  def staged_chapter(position: 1, title: "A staged root", intent: "the question",
                     expansion_kind: "refinement", expansion_set_by: "model",
                     expansion_reason: "the proposer's why")
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id, position: position,
                                   title: title, intent: intent, state: "proposed",
                                   source: "propose", expansion_kind: expansion_kind,
                                   expansion_set_by: expansion_set_by,
                                   expansion_reason: expansion_reason)
  end

  def accepted_chapter(position: 1, title: "An accepted chapter")
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id, position: position,
                                   title: title, intent: "its question", state: "active")
  end

  def staged_question(need: "a staged question", chapter_id: nil, parent_id: nil,
                      expansion_kind: nil, expansion_set_by: nil, expansion_reason: nil,
                      state: "proposed")
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                    phase_id: @session.fetch(:phase_id), need: need, state: state,
                                    chapter_id: chapter_id, chapter_reason: chapter_id ? "the filing's why" : nil,
                                    parent_id: parent_id, expansion_kind: expansion_kind,
                                    expansion_set_by: expansion_set_by,
                                    expansion_reason: expansion_reason)
  end

  def chapter_row(position) = conn[:chapters].where(quest_id: @quest_id, position: position).first

  def aliases
    conn[:v_question].where(quest_id: @quest_id).order(:question_seq)
                     .select_map([:id, :question_seq])
  end

  # ── accept ─────────────────────────────────────────────────────────────

  def test_accept_changes_only_the_state_of_a_chapter
    id = staged_chapter
    before = conn[:chapters].where(id: id).first
    out = dispose(position: 1, disposition: "accept")
    after = conn[:chapters].where(id: id).first

    assert_equal "active", after[:state]
    assert_equal before.except(:state), after.except(:state),
                 "title, intent, position, source, stance and every timestamp are the proposal's"
    assert_includes out, "ACTIVE"
  end

  def test_accept_makes_a_question_open_and_it_joins_the_queue_there_and_nowhere_else
    chapter_id = accepted_chapter
    id = staged_question(need: "is the window ten or thirty", chapter_id: chapter_id)

    refute_includes Kquest::Queries::SurveyQueue.new(conn: conn).entries(quest_id: @quest_id).all
                                                 .map { |e| e[:id] }, id
    assert_empty Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id)[:chapters]
                            .first[:on_path_needs]

    dispose(question: "Q1", disposition: "accept")

    assert_equal "open", conn[:frontier_entries].where(id: id).first[:state]
    assert_includes Kquest::Queries::SurveyQueue.new(conn: conn).entries(quest_id: @quest_id).all
                                                .map { |e| e[:id] }, id
    assert_equal 1, Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id)[:chapters]
                             .first[:on_path_needs].size
  end

  def test_accepting_changes_no_q_alias
    accepted_chapter
    staged_question(need: "first staged", chapter_id: chapter_row(1)[:id])
    staged_question(need: "second staged", chapter_id: chapter_row(1)[:id])
    before = aliases
    assert_equal 2, before.size

    dispose(question: "Q1", disposition: "accept")
    assert_equal before, aliases, "the alias is ranked by opened_at, which the accept never rewrites"
    assert_equal "open", conn[:frontier_entries].where(id: before.find { |_, s| s == 1 }.first).first[:state]
  end

  # ── reject ─────────────────────────────────────────────────────────────

  def test_reject_deletes_the_staged_chapter_and_frees_its_position
    id = staged_chapter(position: 3)
    out = dispose(position: 3, disposition: "reject")
    assert_nil conn[:chapters].where(id: id).first
    assert_includes out, "DELETED"
    assert_includes out, "position 3 is free again"
  end

  def test_reject_deletes_a_staged_question
    accepted_chapter
    id = staged_question(need: "a staged question", chapter_id: chapter_row(1)[:id])
    dispose(question: "Q1", disposition: "reject")
    assert_nil conn[:frontier_entries].where(id: id).first
  end

  def test_the_reference_tripwire_bites_and_the_row_survives
    id = staged_chapter(position: 2, title: "A staged root")
    # PLANTED DIRECTLY (§AC2's own posture): bypassing the writers, because
    # every writer refuses a staged chapter and the tripwire must hold anyway.
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                    phase_id: @session.fetch(:phase_id),
                                    need: "a need planted against the staged chapter",
                                    chapter_id: id, chapter_reason: "planted")

    assert_refusal("dispose", "proposal-referenced",
                   slots: {target: "ch.2 \"A staged root\"", held: "a filed need (Q1)"}) do
      dispose(position: 2, disposition: "reject")
    end
    refute_nil conn[:chapters].where(id: id).first, "the row survives the refusal"
    assert_equal 1, conn[:frontier_entries].where(quest_id: @quest_id).count
  end

  # ── the operator's stance override, the two parent edges ───────────────

  def test_the_override_survives_the_accept_and_every_later_read
    id = staged_chapter(position: 1, expansion_kind: "refinement",
                        expansion_set_by: "model", expansion_reason: "the proposer's why")
    dispose(position: 1, disposition: "accept", expansion: "rival",
            reason: "the operator judges it an alternative explanation")

    row = conn[:chapters].where(id: id).first
    assert_equal "rival", row[:expansion_kind]
    assert_equal "operator", row[:expansion_set_by]
    assert_equal "the operator judges it an alternative explanation", row[:expansion_reason]

    # Every reader is a READ: none rewrites the override.
    Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: @quest_id)
    Kquest::Queries::Theta.new(conn: conn).chapters(quest_id: @quest_id)
    Kquest::Queries::ChapterMap.new(conn: conn).map(quest_id: @quest_id)
    edit(position: 1, intent: "a sharper intent")
    row = conn[:chapters].where(id: id).first
    assert_equal "rival", row[:expansion_kind], "an edit of an unrelated field leaves it alone"
    assert_equal "operator", row[:expansion_set_by]
    assert_equal "the operator judges it an alternative explanation", row[:expansion_reason]
  end

  def test_the_override_also_lands_on_a_staged_descent_at_accept
    # A stance describes an EDGE, so the second edge that can carry an
    # override is a staged DESCENT (its `parent_id` is set; a root-level
    # filing has no edge — `ck_frontier_expansion_provenance` is that law).
    accepted_chapter
    parent_id = staged_question(need: "the parent question", chapter_id: chapter_row(1)[:id],
                                state: "open")
    id = staged_question(need: "a staged descent", parent_id: parent_id,
                         expansion_kind: "refinement", expansion_set_by: "model",
                         expansion_reason: "the proposer's why")
    alias_of_child = Kquest::Queries::QuestionTree.new(conn: conn)
                        .position(entry_id: id)[:question_seq]
    dispose(question: "Q#{alias_of_child}", disposition: "accept", expansion: "rival",
            reason: "the operator's judgement")
    row = conn[:frontier_entries].where(id: id).first
    assert_equal "open", row[:state]
    assert_equal "rival", row[:expansion_kind]
    assert_equal "operator", row[:expansion_set_by]
    assert_equal "the operator's judgement", row[:expansion_reason]
  end

  # I56 §S7.3: the refusal NARROWED to the MAP ROOT (parent_id AND chapter_id
  # both NULL). A ROOT-LEVEL FILING (chapter_id SET, parent_id NULL) now
  # carries the triple — the operator's override on it is WRITTEN with the
  # accept (expansion_set_by=operator, the operator's own why). The map-root
  # override is refused, its line naming the fix (L9).
  def test_an_override_on_a_root_level_filing_is_written_with_the_accept
    accepted_chapter(position: 1)
    id = staged_question(need: "a staged root-level question",
                         chapter_id: chapter_row(1)[:id])
    alias_of_row = Kquest::Queries::QuestionTree.new(conn: conn)
                     .position(entry_id: id)[:question_seq]

    out = dispose(question: "Q#{alias_of_row}", disposition: "accept", expansion: "rival",
                  reason: "the operator judges it an alternative explanation")
    assert_includes out.to_s, "OPEN", "the override rides the accept"
    row = conn[:frontier_entries].where(id: id).first
    assert_equal "open", row[:state]
    assert_equal "rival", row[:expansion_kind], "the override's stance is written"
    assert_equal "operator", row[:expansion_set_by], "the setter is the operator"
    assert_equal "the operator judges it an alternative explanation", row[:expansion_reason]
  end

  def test_an_override_on_a_map_root_is_refused_and_names_the_fix
    accepted_chapter(position: 1)
    id = staged_question(need: "a staged map root")
    alias_of_row = Kquest::Queries::QuestionTree.new(conn: conn)
                     .position(entry_id: id)[:question_seq]

    refused = assert_refusal("dispose", "stance-unknown",
                             slots: {got: "expansion=rival on the MAP ROOT Q#{alias_of_row} " \
                                         "(parent_id IS NULL AND chapter_id IS NULL)",
                                     takes: Kquest::Tools::ProposalCommon::STANCES.join(" | ")}) do
      dispose(question: "Q#{alias_of_row}", disposition: "accept", expansion: "rival",
              reason: "the operator judges it an alternative explanation")
    end
    assert_includes Kquest::Tools::Texts.refusal_classes("dispose"), "stance-unknown",
                    "the class is one of dispose's frozen seven (§S3.7), not a generic backstop"
    assert_includes refused.message, "MAP ROOT", "the line locates the shape"
    assert_includes refused.message, "no expansion= and no reason=",
                    "the line names the fix (L9), not just the fault"

    row = conn[:frontier_entries].where(id: id).first
    assert_equal "proposed", row[:state], "the refusal wrote nothing — the row is still staged"
    assert_nil row[:expansion_kind], "and no triple was invented for it"
  end

  # ── edit ───────────────────────────────────────────────────────────────

  def test_edit_writes_exactly_the_named_fields
    id = accepted_chapter(position: 1, title: "Before")
    before = conn[:chapters].where(id: id).first
    edit(position: 1, title: "After")
    after = conn[:chapters].where(id: id).first
    assert_equal "After", after[:title]
    assert_equal before[:intent], after[:intent], "an unnamed field is untouched"
    assert_equal before[:state], after[:state]
    assert_equal before[:position], after[:position]
  end

  def test_edit_writes_theta_with_its_provenance
    id = accepted_chapter
    edit(position: 1, theta: "depth", reason: "this chapter is load-bearing")
    row = conn[:chapters].where(id: id).first
    assert_equal "depth", row[:theta]
    assert_equal "operator", row[:theta_set_by]
    assert_equal "this chapter is load-bearing", row[:theta_reason]
  end

  def test_edit_writes_the_stance_with_the_operator_as_its_setter
    id = staged_chapter(position: 1)
    edit(position: 1, expansion: "rival", reason: "an alternative explanation")
    row = conn[:chapters].where(id: id).first
    assert_equal "rival", row[:expansion_kind]
    assert_equal "operator", row[:expansion_set_by]
    assert_equal "an alternative explanation", row[:expansion_reason]
  end

  def test_neither_verb_declares_a_state_parameter
    # ONE DOOR PER TRANSITION (§S3.3/§S9): the parameters are read here, so a
    # second accept door cannot exist in the schema the way the first one
    # does. `position` IS `edit`'s address (it is how the row is named); what
    # `edit` cannot do is re-address it or change its lifecycle.
    %w[Dispose Edit].each do |klass|
      declared = Kquest::Tools.const_get(klass).new(
        conn: conn, session: @operator, ledger: nil, config: default_config
      ).parameters.fetch("properties").keys
      refute_includes declared, "state", "#{klass} declares no state parameter"
    end
    assert_includes Kquest::Tools::Edit.new(conn: conn, session: @operator, ledger: nil,
                                           config: default_config)
                              .parameters.fetch("properties").keys, "position",
                    "position is edit's address, never a value it writes"
  end

  def test_edit_refuses_no_fields_theta_unknown_and_reason_required
    accepted_chapter
    assert_refusal("edit", "no-fields",
                   slots: {fields: "title=, intent=, theta=, expansion=, move_to="}) do
      edit(position: 1)
    end
    assert_refusal("edit", "theta-unknown",
                   slots: {got: "sideways", takes: "depth | balanced | breadth"}) do
      edit(position: 1, theta: "sideways", reason: "r")
    end
    assert_refusal("edit", "reason-required", slots: {field: "theta="}) do
      edit(position: 1, theta: "depth")
    end
    assert_refusal("edit", "reason-required", slots: {field: "expansion="}) do
      edit(position: 1, expansion: "aspect")
    end
    assert_equal "An accepted chapter", chapter_row(1)[:title]
    assert_nil chapter_row(1)[:theta]
  end

  def test_edit_refuses_an_unknown_chapter
    assert_refusal("edit", "unknown-chapter", slots: {chapter: "7"}) do
      edit(position: 7, title: "nothing")
    end
  end

  # ── the actor, both layers (§S3.5) ─────────────────────────────────────

  def test_the_driver_gate_refuses_an_agent_session_and_writes_nothing
    id = staged_chapter(position: 1)
    assert_refusal("dispose", "operator-only", slots: {driver: "orchestrator"}) do
      agent_dispose(position: 1, disposition: "accept")
    end
    assert_equal "proposed", conn[:chapters].where(id: id).first[:state]

    assert_refusal("edit", "operator-only", slots: {driver: "orchestrator"}) do
      agent_edit(position: 1, title: "the agent's pen")
    end
    assert_equal "A staged root", conn[:chapters].where(id: id).first[:title]
  end

  def test_the_registration_is_the_first_layer
    assert_equal %w[web_search web_fetch agenda_stage propose],
                 Kquest::Orchestrator::BriefingExecutor::BRIEFING_SURFACE,
                 "one out (topic_questions), one in (propose) — the same count"
    phase = Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE
    assert_includes phase, "propose", "a build round can propose (§2.5)"
    refute_includes phase, "dispose"
    refute_includes phase, "edit"
  end

  # ── the census's name set and its two readings ─────────────────────────

  def test_the_registered_name_set_is_exactly_the_base_minus_one_plus_three
    # I64 section-review re-aim: `section_review` joins beside the report pair
    expected = (%w[claim_add evidence_add claim_set node_get edge_add frontier_add frontier_close
                   frontier_file frontier_list chapter_build status search list paths mass neighbors
                   source_read source_grep source_list web_search web_fetch agenda_stage retrieve
                   report_draft report_bind section_review quest_status subagent_spawn subagent_status] +
                %w[propose dispose edit]).sort
    assert_equal expected, Kquest::Tools::TOOL_CLASSES.keys.sort,
                 "the set is the property; the count is a reading (§G10)"
    assert_equal 32, Kquest::Tools::TOOL_CLASSES.size # I64 section-review re-aim: 31 → 32
    refute_includes Kquest::Tools::TOOL_CLASSES.keys, "topic_questions"
  end

  def test_the_four_census_able_refusals_the_entry_names_exist_and_name_the_fix
    {
      "propose" => %w[proposal-pace chapter-not-accepted],
      "dispose" => %w[not-proposed operator-only]
    }.each do |tool, classes|
      classes.each do |class_id|
        line = Kquest::Tools::Texts.frozen_refusal(tool, class_id)
        assert_match(/\AREFUSAL: /, line)
        assert_operator line.length, :>, 120, "#{tool}:#{class_id} names the fix, not just the fault"
      end
    end
    assert_equal "PROPOSAL-PACE", Kquest::Tools::Texts.error_class("propose", "proposal-pace")
    assert_equal "CHAPTER-NOT-ACCEPTED", Kquest::Tools::Texts.error_class("propose", "chapter-not-accepted")
    assert_equal "NOT-PROPOSED", Kquest::Tools::Texts.error_class("dispose", "not-proposed")
    assert_equal "OPERATOR-ONLY", Kquest::Tools::Texts.error_class("dispose", "operator-only")
  end

  def test_not_proposed_refuses_an_already_accepted_row
    accepted_chapter(position: 1)
    assert_refusal("dispose", "not-proposed",
                   slots: {target: "ch.1 \"An accepted chapter\"", state: "active"}) do
      dispose(position: 1, disposition: "accept")
    end
  end

  # ── I51 `briefing-pen`: the lifecycle dispositions and the order ──────

  # retire → the chapter leaves the accepted scope: the outline counts it
  # `out_of_scope`, it stops being owed, and its sections stay in the DOCUMENT
  # (a retired chapter is still an address — the operator can restore it).
  # MEASURED, not assumed: `totals.sections` does NOT drop (the reader walks
  # every non-staged chapter), `owed` drops by its owed sections and
  # `out_of_scope` rises by exactly its section count.
  def test_retire_takes_an_active_chapter_out_of_scope_and_restore_reverses_it
    accepted_chapter(position: 1, title: "one")
    accepted_chapter(position: 2, title: "two")
    accepted_chapter(position: 3, title: "three")
    reader = Kquest::Queries::ContractedOutline.new(conn: conn)

    before = reader.call(quest_id: @quest_id)
    reply = dispose(position: 2, disposition: "retire")
    after = reader.call(quest_id: @quest_id)

    assert_includes reply, "retired: ch.2 \"two\" is RETIRED"
    assert_includes reply, "NOT owed and NOT a section"
    assert_includes reply, "0 filed question(s), 0 linked claim(s)"
    assert_includes reply, "downward routing of a retired chapter is NOT built"
    assert_equal "retired", chapter_row(2).fetch(:state)
    assert_equal before[:totals][:owed] - 1, after[:totals][:owed],
                 "a retired chapter is not owed (BRIEF §6 L3)"
    assert_equal before[:totals][:out_of_scope] + 1, after[:totals][:out_of_scope],
                 "and the outline counts it out_of_scope"
    assert_equal before[:totals][:sections], after[:totals][:sections],
                 "the DOCUMENT still lists its address — measured, not assumed"
    assert_equal "retired",
                 after[:sections].find { |sec| sec[:address] == "2" }.fetch(:chapter)[:state],
                 "the row keeps its place, with its own state"

    restored = dispose(position: 2, disposition: "restore")
    assert_includes restored, "restored: ch.2 \"two\" is ACTIVE"
    assert_equal "active", chapter_row(2).fetch(:state)
    assert_equal before, reader.call(quest_id: @quest_id),
                 "restore reverses it byte-for-byte (the same graph, the same payload)"
  end

  def test_retire_names_what_stands_under_the_chapter
    id = accepted_chapter(position: 1, title: "one")
    staged_question(need: "filed beside it", chapter_id: id, state: "open")

    reply = dispose(position: 1, disposition: "retire")

    assert_includes reply, "1 filed question(s), 0 linked claim(s)",
                    "the operator retires with the number in hand (note §2.7 Hazard 5)"
  end

  def test_retire_refuses_a_staged_chapter_and_restore_refuses_an_active_one
    staged_chapter(position: 1, title: "A staged root")
    assert_refusal("dispose", "not-active",
                   slots: {target: "ch.1 \"A staged root\"", state: "proposed"}) do
      dispose(position: 1, disposition: "retire")
    end
    assert_equal "proposed", chapter_row(1).fetch(:state), "the refusal wrote nothing"

    accepted_chapter(position: 2, title: "An accepted chapter")
    assert_refusal("dispose", "not-retired",
                   slots: {target: "ch.2 \"An accepted chapter\"", state: "active"}) do
      dispose(position: 2, disposition: "restore")
    end
  end

  def test_a_question_has_no_retirement_door
    id = staged_question(need: "a staged question", chapter_id: accepted_chapter(position: 1))

    assert_refusal("dispose", "not-proposed",
                   slots: {target: "Q1", state: "proposed"}) do
      dispose(question: "Q1", disposition: "retire")
    end
    assert_equal "proposed", conn[:frontier_entries].where(id: id).get(:state)
  end

  # `move_to`: contiguous, collision-free (the lock), and a success when it
  # names the place the row already holds.
  def test_move_to_renumbers_contiguously_and_keeps_the_other_fields
    accepted_chapter(position: 1, title: "one")
    accepted_chapter(position: 2, title: "two")
    accepted_chapter(position: 3, title: "three")

    reply = edit(position: 3, move_to: 1, title: "three, renamed")

    assert_includes reply, "moved: ch.3 \"three\" → position 1 of 3"
    assert_includes reply, "renumbered 1..3 contiguously"
    assert_includes reply, "the outline's addresses are POSITIONAL"
    assert_includes reply, "wrote title", "the field write rode the same call"
    assert_equal [[1, "three, renamed"], [2, "one"], [3, "two"]],
                 conn[:chapters].where(quest_id: @quest_id).order(:position)
                                .select_map(%i[position title]),
                 "the order is 1..N with no gap and no duplicate"
  end

  def test_move_to_swaps_without_colliding_on_the_unique_position
    accepted_chapter(position: 1, title: "one")
    accepted_chapter(position: 2, title: "two")

    edit(position: 1, move_to: 2)

    assert_equal [[1, "two"], [2, "one"]],
                 conn[:chapters].where(quest_id: @quest_id).order(:position)
                                .select_map(%i[position title])
  end

  def test_move_to_the_current_position_succeeds_and_says_so
    accepted_chapter(position: 1, title: "one")
    accepted_chapter(position: 2, title: "two")

    reply = edit(position: 2, move_to: 2)

    assert_includes reply, "stays at position 2"
    assert_includes reply, "nothing to renumber"
    assert_equal [[1, "one"], [2, "two"]],
                 conn[:chapters].where(quest_id: @quest_id).order(:position)
                                .select_map(%i[position title])
  end

  def test_move_to_outside_the_range_is_position_unknown
    accepted_chapter(position: 1, title: "one")
    accepted_chapter(position: 2, title: "two")

    assert_refusal("edit", "position-unknown", slots: {got: "9", range: "1..2"}) do
      edit(position: 1, move_to: 9)
    end
    assert_refusal("edit", "position-unknown", slots: {got: "0", range: "1..2"}) do
      edit(position: 1, move_to: 0)
    end
    assert_equal [[1, "one"], [2, "two"]],
                 conn[:chapters].where(quest_id: @quest_id).order(:position)
                                .select_map(%i[position title]),
                 "a refused move wrote nothing"
  end

  def test_move_to_counts_staged_rows_in_the_order
    accepted_chapter(position: 1, title: "one")
    staged_chapter(position: 2, title: "A staged root")

    edit(position: 1, move_to: 2)

    assert_equal [[1, "A staged root"], [2, "one"]],
                 conn[:chapters].where(quest_id: @quest_id).order(:position)
                                .select_map(%i[position title]),
                 "a staged row keeps its place in the order (it has a position by construction)"
  end

  def test_target_required_refuses_two_targets_and_none
    assert_refusal("dispose", "target-required",
                   slots: {got: "position= AND question=", disposition: "accept | reject"}) do
      dispose(position: 1, question: "Q1", disposition: "accept")
    end
    assert_refusal("dispose", "target-required",
                   slots: {got: "the call (no position=, no question=)",
                           disposition: "accept | reject"}) do
      dispose(disposition: "accept")
    end
  end
end

Minitest.after_run { puts "DISPOSE_EDIT_OK" }

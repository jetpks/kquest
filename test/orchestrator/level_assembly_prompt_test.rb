# frozen_string_literal: true

require "json"
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"
require_relative "../../lib/kquest/orchestrator/phase_contract"

# THE LEVEL PROMPT BLOCKS (I65 `ladder-assembly`, AC2/AC4/AC3; R7): the
# carrier sentence and the criteria table render per level with each
# criterion's SIDE (the ONE frozen table `LEVEL_CRITERIA` — the prompt never
# re-derives a side), the redraft round carries the level's un-named list
# (R1) INSTEAD of the assembly block, the thin-set signal rides a level
# round's boundary state like any kind's (§S2.8 — a VALUE, never a guard),
# the five frozen refusal texts live ONCE each (AC3), and a verdict-less
# level round is UNTERMINAL — `terminal_artifact?` false and `mark_phase!`
# raising the LEVEL-UNJUDGED refusal (AC2's backstop).
class LevelAssemblyPromptTest < Minitest::Test
  non_transactional! "the rig walks real phases; cleanup by user in teardown"

  FIXTURES = File.expand_path("../../lib/kquest/tools/fixtures", __dir__)

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @runner = Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: nil)
    @user_ids = []
    mint_task_text
  end

  def teardown
    @user_ids.each { |uid| OrchestratorFixtures.cleanup(conn, user_id: uid) }
  end

  # The task-text rows are config data the cleanup sweep empties — the
  # finish-refusal rig's law; `instructions` needs the kind's row + preamble.
  def mint_task_text
    conn[:tool_config].where(key: "phase_task_text.verification").delete
    conn[:tool_config].insert(key: "phase_task_text.verification",
                              text_value: "Judge the assembled sections.",
                              provenance: "test-minted config data")
    OrchestratorFixtures.seed_preamble(conn)
  end

  # A quest with TWO chapters; chapter 1 holds two ACCEPTED question
  # sections (the direct accepted plant — R6's write, the levels rig's
  # idiom); chapter 2 stands with no material.
  def mint_assembled_quest
    t = OrchestratorFixtures.mint_tenancy(conn)
    user_id, quest_id = t.fetch(:user_id), t.fetch(:quest_id)
    @user_ids << user_id
    ch1 = conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: 1,
                                 title: "chapter one", state: "active", source: "prompt")
    conn[:chapters].insert(user_id: user_id, quest_id: quest_id, position: 2,
                           title: "chapter two", state: "active", source: "prompt")
    assembled = 2.times.map do |i|
      spawned = mint_phase(user_id, quest_id, "synthesis")
      q = conn[:frontier_entries].insert(
        user_id: user_id, quest_id: quest_id, need: "assembled question #{i + 1}",
        uncertainty: 3, relevance: 3, state: "open",
        spawned_by_phase_id: spawned, chapter_id: ch1, chapter_set_by: "model",
        opened_at: Time.now - (50 - i)
      )
      row_id = conn[:section_drafts].insert(user_id: user_id, quest_id: quest_id,
                                            section_question_id: q,
                                            deliverable: "the accepted prose of 1.#{i + 1}.",
                                            revision: 1, accepted_at: Time.now)
      {address: "1.#{i + 1}", draft_row_id: row_id, draft_revision: 1,
       title: "assembled question #{i + 1}"}
    end
    [user_id, quest_id, assembled]
  end

  def mint_phase(user_id, quest_id, kind)
    round = conn[:phases].where(quest_id: quest_id, kind: kind).count + 1
    conn[:phases].insert(user_id: user_id, quest_id: quest_id, kind: kind,
                         round_no: round, attempt_no: 1, state: "running",
                         started_at: Time.now - 5, created_at: Time.now - 5)
  end

  # The mint's exact carrier shape, planted (the levels rig's idiom).
  def level_phase!(user_id, quest_id, level:, chapter:, assembled: [], mechanical: [],
                   level_defects: nil)
    phase_id = mint_phase(user_id, quest_id, "verification")
    state = {level: level, chapter: chapter, assembled: assembled, mechanical: mechanical}
    state[:level_defects] = level_defects if level_defects
    conn[:phases].where(id: phase_id).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => state))
    )
    conn[:phases].where(id: phase_id).first
  end

  def contract_for(user_id, quest_id, phase)
    Kquest::Orchestrator::PhaseContract.new(
      conn: conn, quest: conn[:quests].where(id: quest_id).first, phase: phase,
      session: {id: nil, user_id: user_id, quest_id: quest_id, phase_id: phase[:id],
                model: "prompt-model", driver: "orchestrator"},
      config: {process: {}}
    )
  end

  def prompt_for(user_id, quest_id, phase)
    contract_for(user_id, quest_id, phase).assemble_context(0).fetch(:instructions)
  end

  # ── the chapter block: the carrier, the criteria, their sides ───────

  def test_the_chapter_block_carries_the_carrier_sentence_and_the_criteria_with_sides
    user_id, quest_id, assembled = mint_assembled_quest
    phase = level_phase!(user_id, quest_id, level: "chapter", chapter: "1", assembled: assembled)
    prompt = prompt_for(user_id, quest_id, phase)

    assert_includes prompt, 'CHAPTER ASSEMBLY: 1 "chapter one" — round 1 of at most 3.',
                    "the carrier sentence (the round, the cap)"
    assert_includes prompt, "ASSEMBLED (accepted, in outline order):",
                    "the level's material rides the prompt"
    assert_includes prompt, '1.1 "assembled question 1" — revision 1'
    assert_includes prompt, "1.2 \"assembled question 2\" — revision 1"
    assert_includes prompt,
                   "NOT ASSEMBLED (promised, not accepted — a gap here is recorded without section:): none"
    criteria = Kquest::Orchestrator::PhaseContract::LEVEL_CRITERIA
               .select { |row| row[:level] == "chapter" }
               .map { |row| "CRITERION - #{row[:criterion]} (#{row[:side]})" }
    criteria.each { |line| assert_includes prompt, line, "the criterion list BY LEVEL, side gated" }
    assert_includes prompt,
                   'YOUR VERDICT: section_review level:"chapter" verdict:"accept", or ' \
                   'verdict:"defects" with defects:[{kind, text, section}] over consistency and intent',
                   "the carrier's verdict sentence"
  end

  def test_the_report_block_groups_by_chapter_and_reads_the_one_coverage
    user_id, quest_id, assembled = mint_assembled_quest
    phase = level_phase!(user_id, quest_id, level: "report", chapter: nil, assembled: assembled)
    prompt = prompt_for(user_id, quest_id, phase)

    assert_includes prompt, "REPORT ASSEMBLY: the accepted set, grouped by chapter.",
                    "the report carrier"
    coverage = Kquest::Queries::SectionCoverage.new(conn: conn)
                   .call(quest_id: quest_id, user_id: user_id)
    assert_includes prompt,
                    "COVERAGE: accepted coverage: #{coverage[:accepted]} of #{coverage[:promised]} " \
                    "promised sections accepted",
                    "the ONE coverage payload's numbers, never a second computation"
    assert_includes prompt, "THETA PER CHAPTER (root question, with provenance):",
                    "θ per chapter with provenance (R4)"
    Kquest::Orchestrator::PhaseContract::LEVEL_CRITERIA
      .select { |row| row[:level] == "report" }
      .map { |row| "CRITERION - #{row[:criterion]} (#{row[:side]})" }
      .each { |line| assert_includes prompt, line, "the report's criteria, side gated" }
    assert_includes prompt,
                   'YOUR VERDICT: section_review level:"report" verdict:"accept", or ' \
                   'verdict:"defects" with defects:[{kind, text, section}] over consistency and intent'
  end

  # ── the ONE side table ──────────────────────────────────────────────

  def test_the_side_table_is_one_frozen_table_of_eight_rows
    table = Kquest::Orchestrator::PhaseContract::LEVEL_CRITERIA
    assert_equal 8, table.size, "four per level, each with its side"
    assert_equal %w[chapter chapter chapter chapter report report report report],
                 table.map { |row| row[:level] }
    assert_equal({chapter: %i[model model model mechanical],
                  report: %i[model model mechanical mechanical]},
                 table.group_by { |row| row[:level].to_sym }
                      .transform_values { |rows| rows.map { |row| row[:side] } },
                 "every criterion's SIDE is table data — the machine's three are named")
    # the side gating is the RENDER: the mechanical criteria must not read
    # as the model's to judge — the gate counts the source's 8 side sites.
    source = File.read(File.expand_path("../../lib/kquest/orchestrator/phase_contract.rb", __dir__))
    assert_equal 8, source.scan(/side: :(?:mechanical|model)/).size,
                 "the source carries exactly the table's eight side sites"
  end

  # ── the redraft round carries the level's un-named list (R1) ────────

  def test_the_redraft_round_carries_the_level_s_un_named_list_instead_of_the_block
    user_id, quest_id, = mint_assembled_quest
    list = [{"kind" => "consistency", "text" => "chapters drift apart on the naming law"},
            {"kind" => "intent", "text" => "the chapter's question is not answered"}]
    phase = level_phase!(user_id, quest_id, level: "chapter", chapter: "1",
                         level_defects: list)
    prompt = prompt_for(user_id, quest_id, phase)

    assert_includes prompt, "LEVEL DEFECTS TO ANSWER (chapter 1):", "the redraft's carrier"
    list.each { |d| assert_includes prompt, "[#{d['kind']}] #{d['text']}", "each entry, counted once" }
    refute_includes prompt, "CHAPTER ASSEMBLY:",
                    "the redraft replaces the assembly block — one list, served once (R1)"
    refute_includes prompt, "CRITERION -", "no criteria table on a redraft round"
  end

  # ── the thin-set signal rides a level round's boundary state too ────

  def test_the_thin_set_line_rides_a_level_round_s_boundary_state
    user_id, quest_id, assembled = mint_assembled_quest
    # one more promised section, never accepted — the thin set; the web
    # budget crossed to its threshold (the SR-02 line's operator is `>`)
    spawned = mint_phase(user_id, quest_id, "synthesis")
    conn[:frontier_entries].insert(
      user_id: user_id, quest_id: quest_id, need: "the thin question",
      uncertainty: 3, relevance: 3, state: "open",
      spawned_by_phase_id: spawned, chapter_id: conn[:chapters].where(quest_id: quest_id, position: 2).get(:id),
      chapter_set_by: "model", opened_at: Time.now
    )
    conn[:quests].where(id: quest_id).update(web_call_budget: 2)
    session_id = conn[:sessions].insert(user_id: user_id, quest_id: quest_id,
                                        phase_id: spawned, mode: "autonomous",
                                        driver: "orchestrator", model: "prompt-model",
                                        started_at: Time.now - 5)
    2.times do |i|
      conn[:tool_calls].insert(user_id: user_id, quest_id: quest_id, session_id: session_id,
                               seq: i + 1, tool: "web_search", args: Sequel.lit("'{}'::jsonb"),
                               result: Sequel.lit("'{}'::jsonb"), ok: true)
    end
    phase = level_phase!(user_id, quest_id, level: "chapter", chapter: "1", assembled: assembled)

    assert_includes prompt_for(user_id, quest_id, phase), "SIGNAL: ",
                    "the signal is a VALUE in the boundary state, every kind (§S2.8)"
  end

  # ── the frozen refusal texts live ONCE (AC3) ────────────────────────

  def test_the_frozen_refusal_texts_live_once_each
    {File.join(FIXTURES, "section_review.md") =>
      %w[level-round-required level-section-not-accepted level-kind level-unjudged],
     File.join(FIXTURES, "report_bind.md") => %w[nothing-accepted]}.each do |file, classes|
      text = File.read(file)
      classes.each do |c|
        assert_equal 1, text.scan(/^### refusal: #{c}$/).size,
                     "#{c} lives ONCE in #{File.basename(file)} (AC3)"
        assert_equal 1, text.scan(/^REFUSAL: #{c.upcase}:/).size,
                     "the #{c} line is not duplicated"
      end
    end
  end

  # ── AC2's backstop: a verdict-less level round cannot complete ──────

  def test_a_verdict_less_level_round_is_unterminal_and_mark_phase_refuses
    user_id, quest_id, assembled = mint_assembled_quest
    phase = level_phase!(user_id, quest_id, level: "chapter", chapter: "1", assembled: assembled)

    refute @runner.send(:terminal_artifact?, phase),
           "a LEVEL round without a verdict has NO terminal artifact (AC2)"

    err = assert_raises(Kquest::Engine::Error) do
      @runner.send(:mark_phase!, phase, state: "complete")
    end
    assert_includes err.message, "LEVEL-UNJUDGED", "the in-turn refusal names the class"
    assert_includes err.message, "a chapter round ends only with",
                    "the refusal teaches the round's own level"
    assert_equal "running", conn[:phases].where(id: phase[:id]).get(:state),
                 "the refused call writes nothing"

    # with the verdict recorded the round IS terminal
    state = JSON.parse(conn[:phases].where(id: phase[:id]).get(Sequel.lit("result::text")))
                .fetch("section_review")
    state["verdict"] = "accept"
    state["verdict_level"] = "chapter"
    conn[:phases].where(id: phase[:id]).update(
      result: Sequel.lit("?::jsonb", JSON.generate("section_review" => state))
    )
    assert @runner.send(:terminal_artifact?, conn[:phases].where(id: phase[:id]).first),
           "a level round ends ONLY with its verdict"
  end
end

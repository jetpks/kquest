# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../../lib/kquest/orchestrator/briefing_contract"
require_relative "../../lib/kquest/orchestrator/repair_contract"

# NO CONTRACT MAY SHIP INSTRUCTIONS WITHOUT A SUBJECT (I51 `briefing-pen`;
# AC3, Spec §S2.1/§S2.2). The operator-reported defect
# (notes/finding-20261207T0618Z-repair-session-has-no-topic.md): the repair
# prompt carried the repair law, the carried stop markers and the parity surface
# — and NO `TOPIC:` line, because `RepairContract#instructions` dropped the whole
# inherited boundary block. The agent invented a subject and spent 19 tool calls
# on Brinson/Hood/Beebower in a quest about piña coladas.
#
# Two laws, proved here without a database round trip to a provider:
#   1. the REAL RepairContract carries the topic, the agenda (honest when empty),
#      the topic questions and the θ preference — the whole inherited block;
#   2. a subclass that overrides `#instructions` and drops it RAISES at assembly
#      (the ONE assembly point both conversations inherit), loudly and by name.
class RepairPromptTopicTest < Minitest::Test
  TOPIC = "The history of the piña colada"

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn, topic: TOPIC)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id,
                                     kind: "decompose", round_no: 1, state: "pending")
    @session = conn[:sessions].insert(user_id: @user_id, quest_id: @quest_id,
                                      phase_id: @phase_id, mode: "interactive",
                                      driver: "operator", model: "operator",
                                      purpose: "repair")
    set_task_text("Converse with the operator to decompose the top-level question.")
  end

  def teardown
    conn[:tool_config].where(key: "phase_task_text.briefing").delete
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def set_task_text(text)
    conn[:tool_config].where(key: "phase_task_text.briefing").delete
    conn[:tool_config].insert(key: "phase_task_text.briefing", text_value: text,
                              provenance: "test data (the seeds re-heal at the next prepare)")
  end

  # The contract over a quest row read fresh (the assembler reads the row, not a
  # caller's copy).
  def contract(klass = Kquest::Orchestrator::RepairContract)
    klass.new(conn: conn,
              quest: conn[:quests].where(id: @quest_id).first,
              phase: conn[:phases].where(id: @phase_id).first,
              session: {id: @session, user_id: @user_id, quest_id: @quest_id,
                        phase_id: @phase_id, model: "operator", driver: "operator"},
              config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
                       process: {}, model_config: {}, stop_rules: []},
              ledger: Kquest::Engine::TranscriptLedger.new(
                conn: conn,
                session: {id: @session, user_id: @user_id, quest_id: @quest_id,
                          phase_id: @phase_id, model: "operator", driver: "operator"}
              ))
  end

  def instructions
    @instructions ||= contract.assemble_context(0).fetch(:instructions)
  end

  # ── 1. the subject is unmissable ───────────────────────────────────────

  def test_the_repair_instructions_carry_the_topic_verbatim
    assert_includes instructions, "TOPIC: #{TOPIC}"
    assert_equal 1, instructions.lines.count { |l| l.start_with?("TOPIC: ") }
  end

  def test_the_repair_instructions_carry_the_artefacts_and_the_stance
    assert_includes instructions, "AGENDA STAGED: none yet",
                    "the inherited render — a stewardship session must state honestly that " \
                    "there is no agenda (it is not phase work and must not assume one)"
    assert_includes instructions, "TOPIC QUESTIONS: none proposed yet"
    assert_includes instructions, "STANCE: theta=balanced"
    assert_includes instructions, Kquest::Orchestrator::RepairContract::REPAIR_PROMPT_LAW,
                    "and the repair law is still the repair law"
  end

  def test_the_artefacts_are_read_never_assumed
    OrchestratorFixtures.mint_source(conn, user_id: @user_id, quest_id: @quest_id,
                                     snapshot: "agenda bytes", role: "agenda")
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id, position: 1,
                             title: "the origin question", state: "proposed")

    assert_includes instructions, "AGENDA STAGED: kb:src:"
    assert_includes instructions, "TOPIC QUESTIONS: the origin question",
                    "a STAGED row is listed: the briefing is where it lives (the conversation " \
                    "must see what it has to dispose of)"
  end

  # ── 2. the loud-assembly law ───────────────────────────────────────────

  # A subclass that drops the block — the shape `RepairContract` itself had.
  class StrippingContract < Kquest::Orchestrator::RepairContract
    private

    def instructions
      [REPAIR_PROMPT_LAW, zero_laws, status_surface].compact.join("\n")
    end

    def zero_laws = super
    def status_surface = super
  end

  def test_a_subclass_that_drops_the_boundary_state_raises_at_assembly
    error = assert_raises(Kquest::Engine::Error) { contract(StrippingContract).assemble_context(0) }

    assert_includes error.message, "TOPIC: ", "the message names what is missing"
    assert_includes error.message, "StrippingContract", "and WHICH contract assembled it"
    assert_includes error.message, "re-include boundary_state", "and the fix"
  end

  def test_the_real_contracts_pass_the_same_assertion
    assert_includes instructions, "TOPIC: #{TOPIC}"
    briefing = Kquest::Orchestrator::BriefingContract.new(
      conn: conn, quest: conn[:quests].where(id: @quest_id).first,
      phase: conn[:phases].where(id: @phase_id).first,
      session: {id: @session, user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                model: "operator", driver: "operator"},
      config: {engine: Kquest::Engine.config(conn), tools: Kquest::Tools.config(conn),
               process: {}, model_config: {}, stop_rules: []},
      ledger: Kquest::Engine::TranscriptLedger.new(
        conn: conn,
        session: {id: @session, user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                  model: "operator", driver: "operator"}
      )
    )
    assert_includes briefing.assemble_context(0).fetch(:instructions), "TOPIC: #{TOPIC}",
                    "the briefing door's contract was never the problem — and stays green"
  end
end

Minitest.after_run { puts "TOPIC_LAW_OK" }

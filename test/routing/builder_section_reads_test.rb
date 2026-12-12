# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"

# I70 `console-compose` D4: the builder's three section reads —
# `v_sections_to_review`, `v_sections_to_revise` and `sections_owed` — share
# ONE `SectionDrafts#call` payload per `State.build` (the guards dig the
# totals the payload already carries; three full reader runs per build were
# the console's read amplification). The plant carries a DRAFTED section (a
# closed question filed under an active chapter with a deliverable-carrying
# draft — the shape whose guard totals are non-trivial) while staying on the
# draftable reader's EMPTY common path (the deliverable draft blocks the
# pre-check), so the ONE counted call is the guards' own.
#
# Sentinel SECTION_READS_OK prints from a fully green run of THIS FILE only
# (the Minitest.after_run idiom), column zero, with the MEASURED count.
class BuilderSectionReadsTest < Minitest::Test
  RUN_RESULTS = []
  READS = {}

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id) if @user_id
  end

  def after_teardown
    super
    RUN_RESULTS << failures.empty?
  end

  Minitest.after_run do
    if !RUN_RESULTS.empty? && RUN_RESULTS.all? && READS[:calls]
      puts "SECTION_READS_OK calls=#{READS[:calls]}"
      $stdout.flush
    end
  end

  def test_one_state_build_triggers_exactly_one_section_drafts_call
    tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = tenancy[:user_id]
    quest_id = tenancy[:quest_id]
    # the question's spawn phase (the frontier row's NOT NULL owner)
    phase_id = conn[:phases].insert(user_id: @user_id, quest_id: quest_id,
                                    kind: "decompose", round_no: 1)
    chapter = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: quest_id,
                                       position: 1, title: "the drafted scope")
    question = ProposalFixtures.question(conn, user_id: @user_id, quest_id: quest_id,
                                         phase_id: phase_id, need: "the drafted need",
                                         chapter_id: chapter, state: "closed",
                                         closed_at: Time.now, closure_type: "internal")
    # The deliverable carries a capital S deliberately: the draftable
    # reader's EMPTY-common-path pre-check writes its regex inside a Ruby
    # heredoc, where `\S` reads as the literal `S` (the landed quirk —
    # observed, never fixed here: that file is out of this lane's bounds).
    # With the S the pre-check's NOT EXISTS sees the deliverable draft and
    # refuses the candidate, so the ONE counted call is the guards' own.
    conn[:section_drafts].insert(user_id: @user_id, quest_id: quest_id,
                                 section_question_id: question,
                                 deliverable: "the drafted prose for Stage one", revision: 1)

    record = {calls: 0}
    with_call_spy(record) do
      state = Kquest::Routing::State.build(conn: conn,
                                           quest: conn[:quests].where(id: quest_id).first)
      # the payload the ONE call produced feeds all three reads
      assert_operator state.v_sections_to_review, :>=, 0
      assert_operator state.v_sections_to_revise, :>=, 0
    end
    assert_equal 1, record[:calls],
                 "ONE SectionDrafts#call per build — the three guard reads share it"
    READS[:calls] = record[:calls]
  end

  private

  # A counting spy over `SectionDrafts#call` (the alias dance, restored on
  # block exit — process-safe).
  def with_call_spy(record)
    klazz = Kquest::Queries::SectionDrafts
    klazz.alias_method :__landed_call, :call
    klazz.define_method(:call) do |*args, **kw, &block|
      record[:calls] += 1
      __landed_call(*args, **kw, &block)
    end
    yield
  ensure
    klazz.remove_method :call
    klazz.alias_method :call, :__landed_call
    klazz.remove_method :__landed_call
  end
end

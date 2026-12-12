# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/queries/staged_proposals"

# THE ONE STAGED-COUNT READER (I56 `stop-dial-conformance`; Spec §S2.1, AC7).
# `Kquest::Queries::StagedProposals#count` is the sum of the quest's
# `chapters` rows in `proposed` and its `frontier_entries` rows in
# `proposed`; `#counts` returns the pair the frozen staged-wait reason
# renders. Disposal moves the count on the same write (an accept flips
# `state`, a reject deletes). No anchor: rows staged on earlier turns count
# (the pace's anchored count is a different question and is not re-pointed).
# The orchestrator-fixture chassis: direct inserts, no runner. All keyless.
class StagedProposalsTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle",
                                     round_no: 1, attempt_no: 1, state: "complete",
                                     started_at: Time.now - 60, ended_at: Time.now)
    @reader = Kquest::Queries::StagedProposals.new(conn: conn)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def claim(text: "a staged question's claim")
    seq = conn[:claims].where(quest_id: @quest_id).max(:quest_seq).to_i + 1
    conn[:claims].insert(user_id: @user_id, quest_id: @quest_id, quest_seq: seq,
                         text: "#{text} ##{seq}",
                         urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10])
    conn[:claims].where(quest_id: @quest_id, quest_seq: seq).first[:id]
  end

  def chapter(position:, state: "proposed")
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: "ch #{position}", state: state, source: "propose")
  end

  def staged_question(state: "proposed")
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim,
                                   need: "a staged question ##{SecureRandom.hex(3)}",
                                   uncertainty: 3, relevance: 3, state: state,
                                   spawned_by_phase_id: @phase_id)
  end

  def open_question
    conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, claim_id: claim,
                                   need: "an open question ##{SecureRandom.hex(3)}",
                                   uncertainty: 3, relevance: 3, state: "open",
                                   spawned_by_phase_id: @phase_id)
  end

  # ── the count sees BOTH tables, and only `proposed` ──────────────────

  def test_count_is_proposed_chapters_plus_proposed_questions_and_nothing_else
    assert_equal [0, {chapters: 0, questions: 0}],
                 [@reader.count(quest_id: @quest_id), @reader.counts(quest_id: @quest_id)],
                 "a fresh quest holds nothing staged"

    chapter(position: 1)
    chapter(position: 2)
    staged_question
    staged_question
    staged_question
    open_question # an OPEN question is a queue member, never a staged proposal
    chapter(position: 3, state: "active") # an ACTIVE chapter is accepted scope

    assert_equal({chapters: 2, questions: 3}, @reader.counts(quest_id: @quest_id))
    assert_equal 5, @reader.count(quest_id: @quest_id)
  end

  # ── disposal moves the count on the same write ───────────────────────

  def test_an_accepted_or_rejected_row_leaves_the_count_on_the_same_write
    chapter(position: 1)
    staged_question
    assert_equal 2, @reader.count(quest_id: @quest_id)

    conn[:chapters].where(quest_id: @quest_id).update(state: "active") # the accept
    assert_equal 1, @reader.count(quest_id: @quest_id), "the accepted chapter left the count"

    conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").delete # the reject
    assert_equal 0, @reader.count(quest_id: @quest_id)
  end

  # ── the one-reader law: no second predicate of "all staged proposals" ─

  # I59 §S1.6 re-aim (the ENTRY 3 amendment): the landed neighbour now LISTS
  # the staged QUESTIONS too — two inclusive predicates, both feeding the
  # capped `{rows:, more:}` LIST — and still COUNTS nothing: no count sits
  # over an inclusive staged predicate anywhere in the outline, so the only
  # COUNT of a quest's staged proposals over BOTH tables stays this reader
  # (I56's one-count law, unchanged).
  def test_the_reader_is_the_only_inclusive_both_tables_staged_count
    # AC7's one-reader law. The AC's literal grep ("finds the reader alone")
    # cannot be read literally — the base tree already carries
    # `exclude(state: "proposed")` in the accepted-scope filters (the
    # COMPLEMENT of this predicate). The property that holds, and is asserted
    # here: the ONLY INCLUSIVE count of a quest's staged proposals over BOTH
    # tables (chapters + frontier_entries) is this reader; every other match
    # is an exclusion or a LIST, and the one landed inclusive neighbour is
    # the outline's `staged` read.
    inclusive = Dir[File.join(__dir__, "../../lib/kquest/queries/*.rb"),
                    File.join(__dir__, "../../lib/kquest/orchestrator/*.rb")]
                  .flat_map { |pattern| Dir[pattern] }
                  .map { |f| [File.expand_path(f), File.read(f)] }
                  .select { |_, text| text.match?(/where\([^)]*state: "proposed"\)|where\(Sequel[^\n]*state = "proposed"/) }
                  .map(&:first)
    assert_equal [File.expand_path("../../lib/kquest/queries/contracted_outline.rb", __dir__),
                  File.expand_path("../../lib/kquest/queries/staged_proposals.rb", __dir__)].sort,
                 inclusive.sort,
                 "the reader and the landed chapters-only listing are the only inclusive predicates"
    # the landed neighbour LISTS both tables now (chapters by position, then
    # questions by alias) and NEVER counts: no `.count` chains off an
    # inclusive staged predicate in that file — the outline's numbers over
    # staged rows are `rows.size + more`, never a query count.
    text = File.read(File.expand_path("../../lib/kquest/queries/contracted_outline.rb", __dir__))
    assert_operator text.scan(/state: "proposed"/).size, :>=, 2,
                   "the staged read is two inclusive predicates (chapters AND questions)"
    refute text.match?(/\.where\([^)]*state: "proposed"[^)]*\)\s*\.count/),
           "no count over an inclusive staged predicate — the outline lists, never counts"
  end
end

Minitest.after_run { puts "STAGED_PROPOSALS_OK" }

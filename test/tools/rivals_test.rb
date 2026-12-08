# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/proposal_fixtures"

# THE RIVALS, THROUGH THE REAL TOOLS (I59 `rivals`; AC1, AC2, R4).
#
# The pace is ONE TO THREE and each rival is its own proposal against it; a
# titled chapter lands AT the position the operator named, by the pen's own
# move law; a child may name a parent STAGED in the same turn; and
# `frontier_add` with `expansion=rival` STAGES the same proposed row `propose`
# stages — never a filing. The frozen fixture files are the BYTE SOURCE: every
# refusal is byte-compared through `Texts.refusal` via ToolRig#assert_refusal,
# never copied here.
#
# THE CLOCK IS THE DATABASE'S (the propose_test.rb precedent, stated there):
# `setup` re-stamps `sessions.started_at` from `now()`, so the pace anchor and
# every row's `created_at` are the same instant inside the one transaction.
class RivalsTest < Minitest::Test
  include ToolRig

  def setup
    @t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    mint
    conn[:sessions].where(id: @session[:id]).update(started_at: Sequel.lit("now()"))
  end

  def teardown
    super
    puts format("RIVALS_WALL %-58s %.3fs", name, Process.clock_gettime(Process::CLOCK_MONOTONIC) - @t0)
  end

  def propose(**args) = execute_tool(build_tool("propose"), **args)

  def front_add(**args) = execute_tool(build_tool("frontier_add"), **args)

  def chapters = conn[:chapters].where(quest_id: @quest_id).order(:position).to_a

  def chapter_at(position) = conn[:chapters].where(quest_id: @quest_id, position: position).first

  def entries = conn[:frontier_entries].where(quest_id: @quest_id).to_a

  def staged
    conn[:chapters].where(quest_id: @quest_id, state: "proposed").count +
      conn[:frontier_entries].where(quest_id: @quest_id, state: "proposed").count
  end

  def accept_chapter(position)
    conn[:chapters].where(quest_id: @quest_id, position: position).update(state: "active")
  end

  def alias_of(row)
    seq = Kquest::Queries::QuestionTree.new(conn: conn).position(entry_id: row.fetch(:id))[:question_seq]
    "Q#{seq}"
  end

  def counts_snapshot = [chapters.size, entries.size]

  def assert_nothing_written
    before = counts_snapshot
    yield
    assert_equal before, counts_snapshot, "the refusal preceded every write"
  end

  # ── AC1: the pace is one to three ─────────────────────────────────────

  def test_three_proposals_land_and_the_fourth_is_refused_writing_nothing
    r1 = propose(question: "the question", title: "One", expansion: "aspect", reason: "a")
    assert_includes r1, "STAGED"
    propose(question: "the second", title: "Two", expansion: "aspect", reason: "b")
    propose(question: "the third", title: "Three", expansion: "aspect", reason: "c")
    assert_equal 3, staged
    assert_equal 3, Kquest::Tools::ProposalCommon::PACE_PER_TURN
    assert_nothing_written do
      assert_refusal("propose", "proposal-pace",
                     slots: {count: 3, anchor: build_tool("propose").turn_anchor.utc.iso8601}) do
        propose(question: "the fourth", title: "Four", expansion: "aspect", reason: "d")
      end
    end
    assert_equal 3, staged, "the refusal wrote nothing"
  end

  def test_a_question_plus_two_rivals_is_one_legal_turn_each_rival_its_own_row
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    propose(question: "the parent question", chapter_position: 1, expansion: "aspect",
            reason: "chapter 1 hinges")
    parent = entries.first
    parent_alias = alias_of(parent)

    propose(question: "its first rival", parent: parent_alias, expansion: "rival",
            reason: "an alternative reading")
    propose(question: "its second rival", parent: parent_alias, expansion: "rival",
            reason: "another alternative reading")

    rivals = entries.select { |e| e[:expansion_kind] == "rival" }
    assert_equal 2, rivals.size, "each rival its own proposed row"
    rivals.each do |rival|
      assert_equal "proposed", rival[:state]
      assert_equal parent[:id], rival[:parent_id]
      assert_equal "model", rival[:expansion_set_by]
    end
    assert_equal 3, staged

    # the THIRD rival is the fourth proposal of the turn — refused
    assert_nothing_written do
      assert_refusal("propose", "proposal-pace",
                     slots: {count: 3, anchor: build_tool("propose").turn_anchor.utc.iso8601}) do
        propose(question: "its third rival", parent: parent_alias, expansion: "rival",
                reason: "a third reading")
      end
    end
    assert_equal 2, rivals.size
  end

  def test_operator_asked_escapes_and_is_recorded_verbatim
    propose(question: "one", title: "One", expansion: "aspect", reason: "a")
    propose(question: "two", title: "Two", expansion: "aspect", reason: "b")
    propose(question: "three", title: "Three", expansion: "aspect", reason: "c")
    out = propose(question: "the asked fourth", title: "Four", expansion: "aspect",
                  reason: "the operator asked for more", operator_asked: true)
    assert_includes out, "STAGED"
    row = chapter_at(4)
    assert_equal "proposed", row[:state]
    assert_equal "propose:operator-asked", row[:source], "the ROW says the operator asked"
  end

  # ── AC2: a titled chapter AT the position, by the pen's own move law ──

  def test_a_titled_chapter_at_position_one_lands_at_one_renumbering_contiguously
    propose(question: "the first", title: "One", expansion: "aspect", reason: "a")
    accept_chapter(1)
    propose(question: "the second", title: "Two", expansion: "aspect", reason: "b")
    accept_chapter(2)

    out = propose(question: "the placed one", title: "Placed", expansion: "refinement",
                  reason: "the operator named the place", chapter_position: 1)

    assert_equal ["Placed", "One", "Two"], chapters.map { |c| c[:title] },
                 "the chapter landed AT 1; the others renumbered"
    assert_equal [1, 2, 3], chapters.map { |c| c[:position] },
                 "every chapter 1..N contiguous"
    assert_equal ["proposed", "active", "active"], chapters.map { |c| c[:state] },
                 "only the new row staged"
    assert_equal 1, staged
    assert_includes out, "proposed: ch.1 \"Placed\" is STAGED"
    assert_includes out, "placed at position 1 of 3"
    assert_includes out, "renumbered 1..3 contiguously"
    assert_includes out, "the outline's addresses are POSITIONAL"
  end

  def test_chapter_position_end_is_n_plus_one_and_beyond_is_position_unknown
    propose(question: "the first", title: "One", expansion: "aspect", reason: "a")
    accept_chapter(1)
    propose(question: "the second", title: "Two", expansion: "aspect", reason: "b")
    accept_chapter(2)
    n = 2

    out = propose(question: "the end chapter", title: "At the end", expansion: "aspect",
                  reason: "the end is legal", chapter_position: n + 1)
    assert_equal "At the end", chapter_at(n + 1).fetch(:title), "N+1 is the end"
    # the count is now 3 chapters (ANY state): beyond the end the pen's own
    # class fires, with the range it read (1..N+1 over the CURRENT count)
    total = chapters.size
    assert_equal n + 1, total
    assert_nothing_written do
      assert_refusal("edit", "position-unknown",
                     slots: {got: (total + 2).to_s, range: "1..#{total + 1}"}) do
        propose(question: "beyond the end", title: "Beyond", expansion: "aspect",
                reason: "r", chapter_position: total + 2)
      end
    end
    assert_equal 3, chapters.size
  end

  # ── AC2: a parent staged in the same turn carries a child ─────────────

  def test_a_child_lands_under_a_parent_staged_in_the_same_turn
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    propose(question: "the staged parent", chapter_position: 1, expansion: "aspect",
            reason: "chapter 1 hinges")
    parent = entries.first
    assert_equal "proposed", parent[:state]
    parent_alias = alias_of(parent)

    propose(question: "its rival, same turn", parent: parent_alias, expansion: "rival",
            reason: "the rival reading")

    child = entries.find { |e| e[:parent_id] }
    refute_nil child, "the descent landed under the staged parent"
    assert_equal "proposed", child[:state]
    assert_equal parent[:id], child[:parent_id]

    # a CLOSED parent still refuses — the text names the same-turn case
    conn[:frontier_entries].where(id: parent[:id]).update(
      state: "closed", closed_at: Sequel.lit("now()"), closure_type: "fetch"
    )
    assert_refusal("propose", "parent-not-open",
                   slots: {alias: parent_alias, state: "closed"}) do
      propose(question: "a child of a closed row", parent: parent_alias, expansion: "aspect",
              reason: "r")
    end
  end

  def test_the_parent_not_open_text_names_the_same_turn_case
    text = Kquest::Tools::Texts.refusal("propose", "parent-not-open", alias: "Q1", state: "proposed")
    assert_includes text, "one staged in this same turn (state=proposed)"
    assert_includes text, "a question and its rival are proposed together"
  end

  # ── AC2/R4: frontier_add with a rival STAGES, never files ─────────────

  def test_frontier_add_rival_stages_the_proposed_row_propose_stages
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    propose(question: "the parent question", chapter_position: 1, expansion: "aspect",
            reason: "chapter 1 hinges")
    parent = entries.first
    conn[:frontier_entries].where(id: parent[:id]).update(state: "open")
    parent_alias = alias_of(parent)

    reply = front_add(need: "its rival, staged", parent: parent_alias, expansion: "rival",
                      uncertainty: 4, relevance: 4, reason: "an alternative reading")

    assert_start_with reply, "proposed:", "the reply says it is STAGED (R4)"
    assert_includes reply, "STAGED (state=proposed)"
    assert_includes reply, "(rival by model)"
    assert_includes reply, "the operator disposes of it"
    row = conn[:frontier_entries].where(quest_id: @quest_id, need: "its rival, staged").first
    assert_equal "proposed", row[:state], "a rival is a proposal, never a filing"
    assert_equal "rival", row[:expansion_kind]
    assert_equal "model", row[:expansion_set_by]
    assert_equal parent[:id], row[:parent_id]
  end

  def test_the_pace_counts_a_rival_staged_through_frontier_add
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    propose(question: "the parent question", chapter_position: 1, expansion: "aspect",
            reason: "chapter 1 hinges")
    parent = entries.first
    conn[:frontier_entries].where(id: parent[:id]).update(state: "open")
    parent_alias = alias_of(parent)
    front_add(need: "rival one", parent: parent_alias, expansion: "rival",
              uncertainty: 3, relevance: 3, reason: "r1")
    front_add(need: "rival two", parent: parent_alias, expansion: "rival",
              uncertainty: 3, relevance: 3, reason: "r2")
    front_add(need: "rival three", parent: parent_alias, expansion: "rival",
              uncertainty: 3, relevance: 3, reason: "r3")
    assert_equal 3, staged, "three rivals staged this turn — the pace is full"

    assert_nothing_written do
      assert_refusal("propose", "proposal-pace",
                     slots: {count: 3, anchor: build_tool("propose").turn_anchor.utc.iso8601}) do
        front_add(need: "rival four", parent: parent_alias, expansion: "rival",
                  uncertainty: 3, relevance: 3, reason: "r4")
      end
    end
    assert_equal 3, staged
  end

  def test_a_refinement_descent_is_still_filed_open
    propose(question: "the root chapter", title: "Root", expansion: "aspect", reason: "r")
    accept_chapter(1)
    propose(question: "the parent question", chapter_position: 1, expansion: "aspect",
            reason: "chapter 1 hinges")
    parent = entries.first
    conn[:frontier_entries].where(id: parent[:id]).update(state: "open")
    parent_alias = alias_of(parent)

    reply = front_add(need: "the descent, the work", parent: parent_alias, expansion: "refinement",
                      uncertainty: 4, relevance: 4, reason: "strictly narrower")

    assert_includes reply, "frontier entry opened:", "the work is the agent's own promotion"
    row = conn[:frontier_entries].where(quest_id: @quest_id, need: "the descent, the work").first
    assert_equal "open", row[:state], "a refinement descent is unchanged — filed open"
    assert_equal "refinement", row[:expansion_kind]
  end

  private

  # `assert_start_with` — Minitest ships `assert_start_with` only as a
  # matcher alias in minitest 6; spell it out for 5.
  def assert_start_with(string, prefix, message = nil)
    assert string.to_s.start_with?(prefix.to_s), message || "expected #{string.inspect} to start with #{prefix.inspect}"
  end
end

Minitest.after_run { puts "RIVALS_TOOLS_OK" }

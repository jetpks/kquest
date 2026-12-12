# frozen_string_literal: true

# I66 continuous-acceptance — THE READER (gate `loop-reader`; ruling R1).
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/identity_fixtures"
require_relative "../support/section_loop_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"

class DraftableSectionsTest < Minitest::Test
  non_transactional! "plants commit outside a transaction; cleanup by user in teardown"
  F = SectionLoopFixtures
  @@cells = 0

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @ts = []
  end

  def teardown
    @ts.each { |t| F.cleanup(conn, t) }
  end

  def t!(**kw)
    @ts << F.quest(conn, **kw)
    @ts.last
  end

  def cell(name, actual, expected)
    @@cells += 1
    puts "CELL reader × #{name} -> #{actual.inspect}"
    assert_equal expected, actual, name
  end

  def test_the_subtree_is_the_predicate_and_outline_order_is_the_choice
    t = t!
    q1 = F.question(conn, t, state: "closed", at: Time.now - 60)       # 1.1 — closed, with children
    q2 = F.question(conn, t, state: "open", parent: q1, at: Time.now - 50)    # 1.1.1 open
    q3 = F.question(conn, t, state: "closed", parent: q1, at: Time.now - 45)  # 1.1.2
    q4 = F.question(conn, t, state: "open", parent: q3, at: Time.now - 40)    # a child of 1.1.2
    cell("parent over an open descendant (the chain reads settled)", F.reader(conn, t)[:count], 0)
    F.close!(conn, q2)
    F.close!(conn, q4)
    cell("every question in the subtree closed", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.1 1.1.1 1.1.2])
    F.draft(conn, t, q1, deliverable: "the parent's prose.")
    cell("a deliverable on 1.1", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.1.1 1.1.2])
  end

  def test_every_exclusion_by_name
    t = t!
    a = F.question(conn, t, state: "closed", at: Time.now - 60)  # 1.1
    b = F.question(conn, t, state: "closed", at: Time.now - 50)  # 1.2
    c = F.question(conn, t, state: "closed", at: Time.now - 40)  # 1.3
    d = F.question(conn, t, state: "open", at: Time.now - 30)    # 1.4
    e = F.question(conn, t, state: "closed", at: Time.now - 20)  # 1.5
    f = F.question(conn, t, state: "closed", at: Time.now - 10)  # 1.6
    cell("settled + undrafted under an active chapter", F.reader(conn, t)[:count], 5)
    before = [conn[:section_drafts].where(quest_id: t[:quest_id]).count, conn[:phases].where(quest_id: t[:quest_id]).count]
    F.reader(conn, t)
    cell("the reader writes nothing", [conn[:section_drafts].where(quest_id: t[:quest_id]).count, conn[:phases].where(quest_id: t[:quest_id]).count], before)
    F.draft(conn, t, a, deliverable: "a drafted, unaccepted deliverable.")
    cell("drafted with a deliverable", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.2 1.3 1.5 1.6])
    F.draft(conn, t, b, deliverable: "the accepted prose.", accepted: true)
    cell("accepted", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.3 1.5 1.6])
    conn[:section_drafts].where(quest_id: t[:quest_id], section_question_id: b[:id]).update(accepted_at: nil)
    row_b = conn[:section_drafts].where(section_question_id: b[:id]).first
    conn[:section_defects].insert(user_id: t[:user_id], quest_id: t[:quest_id], section_draft_id: row_b[:id],
                                  draft_revision: 1, kind: "prose", text: "a defect", raised_by: "model",
                                  raised_by_phase_id: F.phase(conn, t, "verification")[:id])
    cell("escalated (a deliverable with an open list)", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.3 1.5 1.6])
    conn[:section_defects].where(quest_id: t[:quest_id]).delete
    conn[:section_drafts].where(id: row_b[:id]).delete
    F.draft(conn, t, c, deliverable: "x", stage_key: "free-form")
    cell("an UNPLACED draft is not the section's draft", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.2 1.3 1.5 1.6])
    pend = F.phase(conn, t, "verification", state: "pending", result: {"section_review" => {"section" => "1.3"}}, at: Time.now - 5)
    cell("a pending scoped round names 1.3 (its loop is open)", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.2 1.5 1.6])
    cell("open_loop names it", F.reader(conn, t)[:open_loop], ["1.3"])
    conn[:phases].where(id: pend[:id]).delete
    conn[:section_drafts].where(quest_id: t[:quest_id]).delete
    conn[:chapters].where(id: t[:chapter_id]).update(state: "further_work")
    cell("a further_work chapter is not being asked", F.reader(conn, t)[:count], 0)
    conn[:chapters].where(id: t[:chapter_id]).update(state: "retired")
    cell("a retired chapter", F.reader(conn, t)[:count], 0)
    conn[:chapters].where(id: t[:chapter_id]).update(state: "active")
    cell("a chapter row is never a section to draft", F.reader(conn, t)[:sections].any? { |s| s[:address] == "1" }, false)
    cell("the open question 1.4 blocks only itself", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.1 1.2 1.3 1.5 1.6])
    _ = d
    _ = e
    _ = f
  end

  # I69 D5 — the cost fix's shipped regression: the EMPTY common path (nothing
  # draftable) builds NO outline — the reader's SQL pre-check short-circuits
  # before `ContractedOutline` (and `SectionDrafts`) run at all. A counting
  # stub around the outline's `call`, restored in ensure (the landed method
  # re-installed from its captured UnboundMethod).
  def test_the_empty_path_builds_no_outline
    t = t!
    F.question(conn, t, state: "open", at: Time.now - 50) # the settle band owes; nothing is draftable
    outlines = 0
    klass = Kquest::Queries::ContractedOutline
    orig = klass.instance_method(:call)
    klass.define_method(:call) do |**kw|
      outlines += 1
      orig.bind_call(self, **kw)
    end
    begin
      cell("the empty path reads count 0 and builds no outline",
           [F.reader(conn, t)[:count], outlines], [0, 0])
    ensure
      klass.remove_method(:call)
      klass.define_method(:call, orig)
    end
    # the landed reader still answers the FULL path through the outline
    F.close!(conn, conn[:frontier_entries].where(quest_id: t[:quest_id]).first)
    cell("the full path still reads through the outline", F.reader(conn, t)[:count], 1)
  end

  # AC1's remaining exclusions and the choice law (the builder's extension).
  def test_bound_running_order_cap_and_the_one_home
    t = t!
    a = F.question(conn, t, state: "closed", at: Time.now - 60)  # 1.1
    b = F.question(conn, t, state: "closed", at: Time.now - 50)  # 1.2
    c = F.question(conn, t, state: "closed", at: Time.now - 40)  # 1.3
    cell("three closed sections", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.1 1.2 1.3])
    cell("outline order is the choice — the FIRST draftable is the route's", F.reader(conn, t)[:sections].first[:address], "1.1")

    # a RUNNING scoped round names 1.1: not draftable, the loop is open
    run = F.phase(conn, t, "synthesis", state: "running",
                  result: {"section_review" => {"section" => "1.1"}}, at: Time.now - 20)
    cell("a RUNNING scoped round names 1.1", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.2 1.3])
    cell("open_loop names the running one", F.reader(conn, t)[:open_loop], ["1.1"])
    conn[:phases].where(id: run[:id]).delete

    # a BOUND draft: the deliverable owns the section for its version (R1:
    # "accepted or bound" — the deliverable clause carries it; pinned by name)
    sp = F.phase(conn, t, "synthesis")
    sid = conn[:sessions].insert(user_id: t[:user_id], quest_id: t[:quest_id], phase_id: sp[:id],
                                 mode: "autonomous", driver: "orchestrator", model: "m")
    version_id = "report-" + Kquest::Pipeline::Base58.encode(SecureRandom.bytes(12))[0, 10]
    handle = IdentityFixtures.handle(:report)
    conn[:report_versions].insert(
      id: version_id, user_id: t[:user_id], quest_id: t[:quest_id], version_seq: 1,
      standing: true, synthesis_phase_id: sp[:id], synthesis_phase_kind: "synthesis",
      created_session_id: sid, model: "m",
      body_blob_key: IdentityFixtures.body_key(conn, quest_id: t[:quest_id], report_handle: handle, version_seq: 1),
      body_sha256: Digest::SHA256.hexdigest("the reader's bound middle"),
      quest_fingerprint: Digest::SHA256.hexdigest("the reader's graph"),
      standing: true, bound_at: Time.now, binding_pass: "reader-test"
    )
    bound = F.draft(conn, t, a, deliverable: "the bound prose.")
    conn[:section_drafts].where(id: bound[:id]).update(bound_version_id: version_id)
    cell("a BOUND draft is not draftable", F.reader(conn, t)[:sections].map { |s| s[:address] }, %w[1.2 1.3])

    # the cap and more: are the reader's honest shape (the outline's own cap)
    r = F.reader(conn, t)
    cell("the cap is the outline's cap and more is honest at this size",
         [r[:cap], r[:more]], [Kquest::Queries::ContractedOutline::OUTLINE_CAP, 0])

    # the ONE home (AC1's mechanical reading): the predicate's definition lives
    # in the reader alone; every other lib mention NAMES the reader (a
    # consumption), the guard's identifier, or the landed outline/question-tree
    # comments — never a second predicate.
    src = {}
    %w[lib/kquest/orchestrator/phase_contract.rb lib/kquest/orchestrator/phase_runner.rb
       lib/kquest/queries/contracted_outline.rb lib/kquest/queries/draftable_sections.rb
       lib/kquest/queries/question_tree.rb].each do |rel|
      src[rel] = File.readlines(File.join(repo_root, rel))
    end
    defs = src.sum { |_f, lines| lines.grep(/def subtree_open|class DraftableSections/).size }
    cell("the predicate is defined ONCE, in the reader", defs, 2) # the class + its subtree helper, one file
    outside = src.reject { |f, _l| f.end_with?("draftable_sections.rb") }
                 .sum { |_f, lines| lines.grep(/subtree_open/).size }
    cell("no second subtree predicate outside the reader", outside, 0)
  end

  def repo_root = File.expand_path("../..", __dir__)

  Minitest.after_run { puts "DRAFTABLE_READER_OK cells=#{@@cells}" }
end

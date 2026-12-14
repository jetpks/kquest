# frozen_string_literal: true

# I66 continuous-acceptance — THE WALKER'S THREE ARMS (gate `loop-walker`).
# ARM (a) immediate, over EVERY θ × stop × band: no outcome differs by θ.
# ARM (c) the trace, one stated abstraction (a repeat ran and drained its
# queue): build → accept → next … → the terminus. The landed walker file
# (`test/db/stop_dial_walker_test.rb`) gains these arms by name; this file is
# the seat's reference for them. The builder adds ARM (b) per band shape and
# the no-outcome-differs-by-θ trace over every (band, shape, stop).
require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"
require_relative "../../lib/kquest/orchestrator/phase_runner"

class ContinuousAcceptanceWalkerTest < Minitest::Test
  non_transactional! "walks real mints; cleanup by user in teardown"
  F = SectionLoopFixtures
  @@cells = 0

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @ts = []
  end

  def teardown
    @ts.each { |t| F.cleanup(conn, t) }
  end

  def test_arm_a_no_outcome_differs_by_theta
    seen = Hash.new { |h, k| h[k] = [] }
    Kquest::Queries::Theta::THETAS.product(Kquest::Queries::Theta::STOPS).each do |theta, stop|
      @ts << (t = F.quest(conn, theta: theta, stop: stop))
      r = F.runner(conn)
      qs = 5.times.map { |i| F.question(conn, t, state: "closed", at: Time.now - (60 - i)) }
      F.question(conn, t, state: "open", at: Time.now - 5)
      F::BANDS.each_with_index do |band, i|
        bp = F.phase(conn, t, band)
        exit_label = F.matched_exit(conn, r, t, bp)
        verdict = F.boundary(conn, r, t, bp)
        newest = F.newest(conn, t)
        c = F.carrier(conn, newest) || {}
        seen[[stop, band]] << [verdict, exit_label, newest[:kind], c["section"], c["return_to"]]
        puts "WALK arm-a #{theta}/#{stop}/#{band} -> #{seen[[stop, band]].last.inspect}"
        @@cells += 1
        assert_equal [:entered, "section-loop", "synthesis", "1.#{i + 1}", band], seen[[stop, band]].last, "#{theta}/#{stop}/#{band}"
        assert_equal "active", conn[:quests].where(id: t[:quest_id]).get(:state)
      end
      _ = qs
    end
    seen.each_value { |v| assert_equal 1, v.uniq.size, "no outcome differs by θ" }
  end

  # ── ARM (b) (R6): a red three-zeros boundary does NOT enter — clean, it
  # does. The dirty plant: a BARE claim (no terminal, no derives, no open
  # frontier entry) — bare_claims reads 1 and the band row's zeros clause
  # refuses; the cascade's own terminus fires instead. The builder's arm.
  def test_arm_b_a_dirty_boundary_does_not_enter_and_a_clean_one_does
    F::BANDS.each do |band|
      @ts << (t = F.quest(conn))
      r = F.runner(conn)
      F.question(conn, t, state: "closed", at: Time.now - 60)
      seq = conn[:claims].where(quest_id: t[:quest_id]).max(:quest_seq).to_i + 1
      bare = conn[:claims].insert(user_id: t[:user_id], quest_id: t[:quest_id], quest_seq: seq,
                                  text: "a bare claim",
                                  urn: "kb:claim:" + Kquest::Pipeline::Base58.encode(Digest::SHA256.digest("#{t[:quest_id]}-bare"))[0, 10])
      bp = F.phase(conn, t, band)
      dirty_exit = F.matched_exit(conn, r, t, bp)
      puts "WALK arm-b #{band} dirty -> #{dirty_exit.inspect}"
      @@cells += 1
      refute_equal "section-loop", dirty_exit, "#{band}: the zeros refuse the entry"
      conn[:claims].where(id: bare).delete
      clean_exit = F.matched_exit(conn, r, t, bp)
      verdict = F.boundary(conn, r, t, bp)
      newest = F.newest(conn, t)
      carrier = F.carrier(conn, newest) || {}
      puts "WALK arm-b #{band} clean -> #{[verdict, clean_exit, carrier['section']].inspect}"
      @@cells += 1
      assert_equal [:entered, "section-loop", "1.1"],
                   [verdict, clean_exit, carrier["section"]], "#{band}: clean, it enters"
    end
  end

  def test_arm_c_the_trace_build_accept_next_to_the_terminus
    @ts << (t = F.quest(conn))
    r = F.runner(conn)
    q1 = F.question(conn, t, state: "closed", at: Time.now - 60)   # 1.1
    q2 = F.question(conn, t, state: "open", at: Time.now - 50)     # 1.2
    trace = []
    # step 1 — the band boundary yields (build question 1.1 → its section is draftable)
    bp = F.phase(conn, t, "settle")
    F.boundary(conn, r, t, bp)
    draft = F.newest(conn, t)
    trace << [:draft, F.carrier(conn, draft)["section"]]
    # steps 2–3 — the section's loop, stated as landed: the draft, then the accept
    F.draft(conn, t, q1, deliverable: "the prose of 1.1.", accepted: true)
    conn[:phases].where(id: draft[:id]).update(state: "complete", started_at: Time.now - 9, ended_at: Time.now - 8)
    F.boundary(conn, r, t, conn[:phases].where(id: draft[:id]).first)
    review = F.newest(conn, t)
    review = conn[:phases].where(id: review[:id]).first
    state = F.carrier(conn, review).merge("verdict" => "accept", "verdict_section" => "1.1", "verdicts" => {"1.1" => "accept"})
    conn[:phases].where(id: review[:id]).update(state: "complete", started_at: Time.now - 7, ended_at: Time.now - 6,
                                                result: Sequel.lit("?::jsonb", JSON.generate("section_review" => state)))
    trace << [:accept, "1.1"]
    # step 4 — the return: the band continues with its queue (the next question)
    F.boundary(conn, r, t, review)
    band_round = F.newest(conn, t)
    trace << [band_round[:kind], band_round[:round_no]]
    assert_equal "settle", band_round[:kind]
    # step 5 — the band round works the next question and completes: its section is draftable
    conn[:frontier_entries].where(id: q2[:id]).update(state: "closed", closed_at: Time.now, closure_type: "internal")
    conn[:phases].where(id: band_round[:id]).update(state: "complete", started_at: Time.now - 5, ended_at: Time.now - 4)
    F.boundary(conn, r, t, conn[:phases].where(id: band_round[:id]).first)
    draft2 = F.newest(conn, t)
    trace << [:draft, F.carrier(conn, draft2)["section"]]
    assert_equal "1.2", F.carrier(conn, draft2)["section"], "build question → accept section → NEXT question"
    # steps 6–7 — 1.2's loop, then the terminus: the band's queue is empty
    F.draft(conn, t, q2, deliverable: "the prose of 1.2.", accepted: true)
    conn[:phases].where(id: draft2[:id]).update(state: "complete", started_at: Time.now - 3, ended_at: Time.now - 2)
    F.boundary(conn, r, t, conn[:phases].where(id: draft2[:id]).first)
    review2 = F.newest(conn, t)
    state2 = F.carrier(conn, review2).merge("verdict" => "accept", "verdict_section" => "1.2", "verdicts" => {"1.2" => "accept"})
    conn[:phases].where(id: review2[:id]).update(state: "complete", started_at: Time.now - 2, ended_at: Time.now - 1,
                                                 result: Sequel.lit("?::jsonb", JSON.generate("section_review" => state2)))
    verdict = F.boundary(conn, r, t, conn[:phases].where(id: review2[:id]).first)
    terminus = F.newest(conn, t)
    trace << [:terminus, verdict, terminus[:kind]]
    puts "WALK arm-c trace -> #{trace.inspect}"
    @@cells += 1
    assert_equal :entered, verdict
    assert_equal "synthesis", terminus[:kind], "the drained band's own terminus row (queue-drained-exit) — the unscoped bind round"
    assert_nil F.carrier(conn, terminus)&.[]("section"), "unscoped: the quest-level round, the ladder's entry"
    assert_equal 2, conn[:section_drafts].where(quest_id: t[:quest_id]).where { accepted_at !~ nil }.count
    refute r.standing_bound_version?(quest_id: t[:quest_id]), "the version binds at the terminus (the builder's full trace)"
  end

  Minitest.after_run { puts "CONTINUOUS_ACCEPTANCE_WALKER_OK cells=#{@@cells}" }
end

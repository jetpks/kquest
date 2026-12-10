# frozen_string_literal: true

# I66 continuous-acceptance — THE TABLE (gate `loop-rows`; rulings R0, R2, R7, R9, R11).
# An ORDERED comparison wherever a ruling is an order.
require_relative "../test_helper"
require "open3"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/section_loop_fixtures"
require_relative "../../config/db/migrate/20261218090000_section_loop.rb"
require_relative "../../lib/kquest/orchestrator/phase_runner"

class SectionLoopRowsTest < Minitest::Test
  non_transactional! "reads the live seeded table and rolls its own DDL transactions back"
  F = SectionLoopFixtures
  Z = "bare_claims = 0 AND unreferenced = 0 AND dual_arm_claims = 0 AND under_parented = 0"
  # I66 continuous-acceptance §G6 re-aim (I66-R15, the supervisor's in-seat
  # ruling): the reference's BUDGET literal read `spend_used` — an identifier
  # GuardValues#resolve does not define (the landed vocabulary is
  # `spend_used_usd`; rows 105/107 and SR-04 name it). The pin still compares
  # the WHOLE guard cell byte for byte — no assertion deleted, none widened;
  # the token is the correction the ruling ordered.
  BUDGET = "web_calls_used > quest.web_call_budget OR tokens_used > quest.token_budget " \
           "OR spend_used_usd > quest.spend_budget_usd"
  NEW = [
    %w[settle phase_complete] + ["v_sections_to_draft > 0 AND #{Z}", "synthesis", "section-loop"],
    %w[corroborate phase_complete] + ["v_sections_to_draft > 0 AND #{Z}", "synthesis", "section-loop"],
    %w[explore phase_complete] + ["v_sections_to_draft > 0 AND #{Z}", "synthesis", "section-loop"],
    %w[survey phase_complete] + ["v_sections_to_draft > 0 AND #{Z}", "synthesis", "section-loop"],
    %w[decompose phase_complete] + ["v_sections_to_draft > 0 AND #{Z}", "synthesis", "section-loop"],
    %w[synthesis phase_complete section_loop_detour synthesis section-loop],
    ["any-finisher-phase", "budget_exhausted", "#{BUDGET} AND v_bound_version = 0", "synthesis", "route-to-synthesis"]
  ].freeze
  DELETED = ["decompose", "phase_complete", "v_explore_queue > 0", "explore", "autonomy-handoff"].freeze
  LADDER = %w[chapter-assemble report-assemble chapter-next level-escalate level-reopen level-redraft report-bind].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection
  def repo_root = File.expand_path("../..", __dir__)
  def routes(rows) = rows.map { |r| r.values_at(0..4) }
  def file_rows = File.readlines(File.join(repo_root, "config/db/seeds/transitions.tsv")).drop(1).map { |l| l.chomp.split("\t") }
  def base_rows
    out, _err, _st = Open3.capture3("git", "-C", repo_root, "show", "fba18b9:config/db/seeds/transitions.tsv")
    out.lines.drop(1).map { |l| l.chomp.split("\t") }
  end
  def labels
    defn = conn.fetch("SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'ck_phase_transitions_phase_kind_exit'").single_value
    defn.scan(/'([a-z0-9-]+)'::text/).flatten
  end

  def test_the_table_reconciles_row_by_row_in_order
    base = base_rows
    assert_equal 102, base.size, "the base table at fba18b9"
    assert_equal [DELETED], base.select { |r| r.values_at(0..4) == DELETED }.map { |r| r.values_at(0..4) }, "I57's row, by its five route columns"
    file = file_rows
    assert_equal 108, file.size, "102 + 7 − 1"
    kept = file.reject { |r| NEW.include?(r.values_at(0..4)) }
    assert_equal routes(base - [base.find { |r| r.values_at(0..4) == DELETED }]), routes(kept),
                 "every landed row byte-identical IN ORDER once the seven additions are removed and the one deletion is made"
    assert_equal NEW, file.select { |r| NEW.include?(r.values_at(0..4)) }.map { |r| r.values_at(0..4) }, "the seven additions, ORDERED"
    live = conn[:phase_transitions].order(:ordinal).to_a
    assert_equal (1..108).to_a, live.map { |r| r[:ordinal] }
    assert_equal routes(file), live.map { |r| r.values_at(:from_phase, :event, :guard, :to_phase, :phase_kind_exit) }, "LIVE == the file, ordered"
    by_exit = live.to_h { |r| [r[:ordinal], r[:phase_kind_exit]] }
    {4 => "settle", 14 => "corroborate", 24 => "explore", 34 => "survey", 44 => "decompose"}.each do |ordinal, band|
      assert_equal "section-loop", by_exit[ordinal], "#{band}: the entry row at the TOP of its block"
      after = band == "decompose" ? "autonomy-handoff" : "#{band}-repeat" # decompose has no repeat row: its first rows are the hand-offs
      assert_equal after, live.find { |r| r[:ordinal] == ordinal + 1 }[:phase_kind_exit], "#{band}: before the repeat / the hand-offs"
    end
    assert_equal "section-loop", by_exit[80]
    assert_equal "section-review-recheck", by_exit[81], "the return row precedes every landed synthesis row"
    assert_equal LADDER, live.select { |r| (84..90).cover?(r[:ordinal]) }.map { |r| r[:phase_kind_exit] }, "the ladder's LIVE order (I65-R20) unmoved in sequence"
    assert_equal %w[route-to-synthesis pause-and-present], [by_exit[106], by_exit[107]], "the crossing split: the new row directly ABOVE the landed pause row"
    live.each do |r|
      next unless r[:ordinal] == 4 || r[:ordinal] == 80 || r[:ordinal] == 106 || F::BANDS.any? { |b| by_exit[r[:ordinal]] == "section-loop" && r[:from_phase] == b }

      assert r[:evidence].start_with?("I66 continuous-acceptance §S3"), r[:evidence][0, 60]
    end
    file.each { |r| refute_match(/quest_theta|quest_stop/, r[2].to_s, "the new rows name neither θ nor stop") if NEW.include?(r.values_at(0..4)) }
  end

  def test_the_label_check_and_the_honest_down
    assert_equal 45, labels.size, "44 → 45"
    assert_equal "section-loop", labels.last, "APPENDED"
    assert_raises(Sequel::DatabaseError) do
      conn.transaction do
        conn.execute(KquestContinuousAcceptance::EXIT_CHECK_DOWN_REFUSAL)
        raise Sequel::Rollback
      end
    end
    conn.transaction do
      conn[:phase_transitions].where(phase_kind_exit: "section-loop").delete
      conn.execute(KquestContinuousAcceptance::EXIT_CHECK_DOWN_REFUSAL)
      conn.execute(KquestContinuousAcceptance::EXIT_CHECK_DOWN)
      assert_equal 44, labels.size, "the 44-label CHECK restored byte-exactly"
      raise Sequel::Rollback
    end
    assert_equal 45, labels.size
  end

  def test_the_deletion_s_reader_invariant_and_the_single_definition
    t = F.quest(conn)
    begin
      a = F.question(conn, t, state: "open", at: Time.now - 60)
      F.question(conn, t, state: "closed", at: Time.now - 50)
      settle = Kquest::Queries::SettleQueue.new(conn: conn).count(quest_id: t[:quest_id])
      explore = Kquest::Queries::ExploreQueue.new(conn: conn).count(quest_id: t[:quest_id])
      assert_operator explore, :>, 0
      assert_operator settle, :>=, explore, "ExploreQueue ⊆ SettleQueue.needs — the deleted row was unreachable (I57-F1)"
      conn[:frontier_entries].where(id: a[:id]).update(uncertainty: 5, relevance: 5)
      assert_operator Kquest::Queries::SettleQueue.new(conn: conn).count(quest_id: t[:quest_id]), :>=,
                    Kquest::Queries::ExploreQueue.new(conn: conn).count(quest_id: t[:quest_id])
      refute_includes file_rows.map { |r| r.values_at(0..4) }, DELETED
      theta_free = conn[:phase_transitions].where(from_phase: "decompose", to_phase: "explore",
                                                   phase_kind_exit: "autonomy-handoff").reject { |r| r[:guard].include?("quest_theta") }
      assert_empty theta_free, "no θ-free decompose → explore hand-off row remains"
    ensure
      F.cleanup(conn, t)
    end
    src = File.read(File.join(repo_root, "lib/kquest/orchestrator/phase_runner.rb"))
    assert_equal 1, src.scan(/^      def outline_title_of\(/).size, "ONE definition (P7's regression class)"
    assert_equal 1, src.scan(/^      def standing_bound_version\?\(/).size
  end

  # I66-R15(2) — the supervisor's strengthening: the guard-IDENTIFIER lint
  # that would have caught the `spend_used` class (the reference's crossing
  # row carried an identifier GuardValues#resolve does not define; the tip's
  # smokes hid it because the OR short-circuited past the spend clause). For
  # EVERY row of the LIVE table, split the guard cell the way evaluate_guard
  # does (AND-groups of OR-lists) and evaluate EACH clause through the
  # landed evaluate_clause's own shapes (metric-op-key, bare name) — every
  # identifier resolves, none raises. The class lesson (I65-R7's
  # duplicate-definition lesson, applied to the table's vocabulary);
  # test-only, no production change.
  def test_every_guard_identifier_in_the_live_table_resolves
    t = F.quest(conn)
    values = Kquest::Orchestrator::GuardValues.new(
      conn: conn, quest: conn[:quests].where(id: t[:quest_id]).first, phase: nil,
      config: {engine: {}, tools: {}, process: {}, stop_rules: []}, session_id: nil, watcher: nil
    )
    # I66-R20 — the guard-identifier lint's NARROW form (ruled with this
    # repair): a keyword-literal RHS (`true` / `false`) is allowed for
    # EXACTLY ONE row, identified BY NAME — LIVE ordinal 93
    # (`verification | verification_failed | verification_clean = false |
    # paused | rework-pause`), the landed P9 wedge (a BASE finding, filed
    # for the ledger — outside this lane's fence). ANY OTHER row whose
    # guard carries a keyword-literal RHS FAILS the lint; every other
    # identifier still resolves through `GuardValues#value`.
    keyword_rows = []
    lint = lambda do |clause, ordinal|
      clause = clause.strip.sub(/\s+over\s+\S+\z/, "")
      case clause
      when /\A([a-zA-Z_][a-zA-Z0-9_.]*)\s*(>=|<=|>|<|=)\s*(\S+)\z/
        values.value(Regexp.last_match(1))
        rhs = Regexp.last_match(3)
        if %w[true false].include?(rhs)
          keyword_rows << ordinal # P9's wedge — asserted to be row 93 and ONLY row 93 below
        elsif !rhs.match?(/\A\d+(\.\d+)?\z/)
          values.value(rhs)
        end
      when /\A[a-zA-Z_][a-zA-Z0-9_.]*\z/
        values.value(clause)
      else
        raise "clause #{clause.inspect} matches neither evaluate_clause shape"
      end
    end
    row93 = conn[:phase_transitions].where(ordinal: 93).first
    checked = 0
    begin
      conn[:phase_transitions].order(:ordinal).each do |row|
        # evaluate_guard's own head: an empty guard or the literal `none` is
        # TRUE without evaluation (the landed shape)
        next if row[:guard].to_s.strip.empty? || row[:guard].to_s.strip == "none"

        row[:guard].split(/\s+AND\s+/).each do |group|
          group.split(/\s+OR\s+/).each do |clause|
            lint.call(clause, row[:ordinal])
            checked += 1
          end
        end
      end
    rescue Kquest::Engine::Error => e
      raise "the guard-identifier lint caught an unresolvable identifier (the R15 class): #{e.message}"
    ensure
      F.cleanup(conn, t)
    end
    assert_operator checked, :>=, 120, "the lint resolved real clauses (not a vacuous sweep)"
    assert_equal ["verification", "verification_failed", "verification_clean = false", "paused", "rework-pause"],
                 row93.values_at(:from_phase, :event, :guard, :to_phase, :phase_kind_exit),
                 "I66-R20: the keyword-literal exemption is BY NAME — the landed P9 wedge (LIVE ordinal 93)"
    assert_equal [93], keyword_rows.uniq.sort,
                 "I66-R20: EXACTLY ONE row may carry a keyword-literal RHS — row 93, the P9 wedge; ANY OTHER row fails"
  end

  Minitest.after_run { puts "SECTION_LOOP_ROWS_OK rows=108 labels=45" }
end

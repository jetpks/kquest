# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
# The migrations' own constants — required, never copied (§S3). `Sequel.migration`
# at each file's foot is a no-op here; the modules are the point.
require_relative "../../config/db/migrate/20261213090000_stop_dial_exits"
require_relative "../../config/db/migrate/20261213100000_root_filing_stance"
require_relative "../../config/db/migrate/20261217090000_ladder_assembly"

# THE SCHEMA IS THE LAW, AND BOTH MIGRATIONS ARE HONEST GOING DOWN (I56
# `stop-dial-conformance`; Spec §S1.5, §S6, AC5).
#
# `hanami db prepare` from a seeded database proves only the happy path; it
# never runs `down` at all. This file is the proof: it drives each migration's
# OWN `DDL_UP`/`DDL_DOWN_REFUSAL`/`DDL_DOWN` constants inside a rolled-back
# transaction (the `report_baselines_migration_test` pattern — a lane that
# edited the migration cannot pass by also editing a transcription here).
#
# Migration 42 widens `ck_phase_transitions_phase_kind_exit` to 30 labels
# (the base's 28 in their landed order, then `map-empty-exit`, `staged-wait`);
# its `down` refuses loudly while any transition row carries either label and,
# with none, restores the 28-label CHECK byte-exactly (the seeded table
# always carries them, so the restore proof deletes the labelled rows inside
# its own rolled-back transaction first — the theta_schema_test precedent).
#
# Migration 43 re-creates `ck_frontier_expansion_provenance` with THREE arms:
# a map root cannot carry a triple; a root filing (chapter, no parent) carries
# all-null or all-set with a non-blank reason; a descent carries all-set. Its
# `down` refuses loudly while any root filing carries a triple and, with none,
# restores the base's two-arm CHECK byte-exactly.
class StopDialSchemaTest < Minitest::Test
  EXIT_28 = %w[
    autonomy-handoff counter-exit mass-floor-gate mass-decay-armed
    mass-decay-primary plateau-cut-backstop drained-exit descent-repeat
    citation-coverage-exit verification-terminal rework-pause
    route-to-synthesis pause-and-present stop-loud drain-entry drain-repeat
    settle-repeat queue-drained-exit corroborate-repeat explore-repeat
    survey-repeat budget-done graph-remediate remediated-return survey-build
    explore-build theta-band-handoff map-promote
  ].freeze
  LANE_LABELS = %w[map-empty-exit staged-wait].freeze
  # I64 section-review: the accept loop's seven exit labels APPEND (D18 —
  # the labels are table vocabulary; the migration widens the CHECK).
  LOOP_LABELS = %w[section-review-rearm section-escalate section-revise
                   section-review-return section-review-recheck
                   section-revise-reenter section-review-enter].freeze
  I47_LABELS = %w[theta-band-handoff map-promote].freeze
  # I65 ladder-assembly: the accept ladder's seven exit labels APPEND after
  # the loop's (D18 — the labels are table vocabulary; the migration widens
  # the CHECK); the migrations' own constant, required never copied (§S3).
  LADDER_LABELS = KquestLadderAssembly::LADDER_EXIT_LABELS.freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "settle")
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def repo_root = File.expand_path("../..", __dir__)

  def labels(name, table)
    defn = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                      "WHERE conname = ? AND conrelid = ?::regclass", name, table)
                .first&.fetch(:def)
    defn && defn.scan(/'([a-z0-9-]+)'::text/).flatten
  end

  def constraint_def(name, table)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ? AND conrelid = ?::regclass",
               name, table).first&.fetch(:def)
  end

  # ── migration 42: the widened exit CHECK ─────────────────────────────

  def test_the_exit_check_carries_30_labels_the_bases_28_then_the_two_new
    live = labels("ck_phase_transitions_phase_kind_exit", "phase_transitions")
    # I64 section-review re-aim: 30 → 37 — the accept loop's seven labels
    # append after the lane's two. I65 ladder-assembly re-aim: 37 → 44 — the
    # accept ladder's seven append after the loop's. I66 continuous-acceptance
    # §G6 re-aim: 44 → 45 — the ONE new label `section-loop` appends last (R2).
    assert_equal 45, live.size, "the base's 28 + map-empty-exit + staged-wait + the seven loop labels + the seven ladder labels + section-loop"
    assert_equal EXIT_28, live.first(28), "every earlier discipline survives, in its landed order"
    assert_equal I47_LABELS, live[26, 2], "I47's two, in their landed order (the lane's two follow)"
    assert_equal LANE_LABELS, live[28, 2], "I56's two, in their landed place"
    assert_equal LOOP_LABELS, live[30, 7], "I64's seven, in their landed place"
    assert_equal LADDER_LABELS, live[37, 7], "I65's seven stay in their landed place (I66's label joins after)"
    assert_equal %w[section-loop], live.last(1), "I66's ONE label appends last — a CHECK is widened, never narrowed"
  end

  def test_a_label_outside_the_widened_check_is_refused
    err = assert_raises(Sequel::CheckConstraintViolation) do
      conn.transaction(savepoint: true) do
        conn[:phase_transitions].insert(ordinal: 9401, from_phase: "settle", event: "phase_complete",
                                        guard: "none", to_phase: "paused",
                                        phase_kind_exit: "no-such-exit", evidence: "stop_dial_schema_test")
      end
    end
    assert_match(/ck_phase_transitions_phase_kind_exit/, err.message)
  end

  def test_the_down_refuses_loudly_while_seeded_rows_carry_the_new_labels
    conn.transaction do
      error = assert_raises(Sequel::DatabaseError) { conn.run(KquestStopDialExits::DDL_DOWN_REFUSAL) }
      assert_includes error.message, "STOP-DIAL-EXITS-DOWN-REFUSED"
      assert_match(/\d+ transition row\(s\) carry map-empty-exit or staged-wait/, error.message)
      raise Sequel::Rollback
    end
    assert_equal 45, labels("ck_phase_transitions_phase_kind_exit", "phase_transitions").size,
                 "the refusal drops nothing — atomic" # I64 re-aim 30 → 37; I65 re-aim 37 → 44; I66 §G6 re-aim 44 → 45
  end

  def test_the_down_restores_the_28_label_check_byte_exactly_once_the_labels_are_gone
    base_def = `git -C #{repo_root} show d2a71d7:config/db/structure.sql`
               .lines.find { |l| l.include?("CONSTRAINT ck_phase_transitions_phase_kind_exit CHECK") }
               .split("CHECK ", 2).then { |parts| "CHECK #{parts.last.strip.sub(/,\z/, '')}" }
    conn.transaction do
      # the data decision a rollback owes: the labelled rows are the
      # operator's to re-seed, so the restore proof clears them first —
      # I64's loop-labelled rows ride the same decision one widening later,
      # I65's ladder-labelled rows one after that, and I66's section-loop
      # rows one after THAT (the 28-label CHECK cannot re-add over THEM)
      conn[:phase_transitions].where(phase_kind_exit: LANE_LABELS + LOOP_LABELS + LADDER_LABELS + %w[section-loop]).delete
      conn.run(KquestStopDialExits::DDL_DOWN_REFUSAL) # zero rows → no refusal
      conn.run(KquestStopDialExits::DDL_DOWN)
      assert_equal base_def,
                   constraint_def("ck_phase_transitions_phase_kind_exit", "phase_transitions"),
                   "the base's 28-label CHECK, restored byte-exactly (the base dump's own def)"
      assert_equal 28, labels("ck_phase_transitions_phase_kind_exit", "phase_transitions").size
      raise Sequel::Rollback
    end
    assert_equal 45, labels("ck_phase_transitions_phase_kind_exit", "phase_transitions").size,
                 "rolled back — the live DDL is untouched" # I64 re-aim 30 → 37; I65 re-aim 37 → 44; I66 §G6 re-aim 44 → 45
  end

  def test_the_up_re_widens_inside_the_rolled_back_transaction
    conn.transaction do
      # I64's loop-labelled rows ride the clear-first decision one widening
      # later, I65's ladder-labelled rows one after that, and I66's
      # section-loop rows one after THAT (the stop-dial DOWN restores the
      # 28-label CHECK, which cannot re-add over THEM)
      conn[:phase_transitions].where(phase_kind_exit: LANE_LABELS + LOOP_LABELS + LADDER_LABELS + %w[section-loop]).delete
      conn.run(KquestStopDialExits::DDL_DOWN_REFUSAL)
      conn.run(KquestStopDialExits::DDL_DOWN)
      conn.run(KquestStopDialExits::DDL_UP)
      assert_equal EXIT_28 + LANE_LABELS,
                   labels("ck_phase_transitions_phase_kind_exit", "phase_transitions"),
                   "the up re-derives the widening"
      raise Sequel::Rollback
    end
  end

  # ── migration 43: the θ-radius CHECK's third arm ─────────────────────

  def entry(**extra)
    conn[:frontier_entries].insert({user_id: @user_id, quest_id: @quest_id,
                                    need: "schema need #{SecureRandom.hex(4)}", uncertainty: 3,
                                    relevance: 3, state: "open",
                                    spawned_by_phase_id: @phase_id}.merge(extra))
  end

  def chapter_id
    @chapter_id ||= conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                           title: "c", state: "active", source: "test")
  end

  def with_three_arm
    conn.transaction do
      conn.run(KquestRootFilingStance::DDL_DOWN_REFUSAL) # all triple-NULL → no refusal
      conn.run(KquestRootFilingStance::DDL_DOWN)
      conn.run(KquestRootFilingStance::DDL_UP)
      yield
      raise Sequel::Rollback
    end
  end

  def test_the_three_arms_partition_the_row_shapes
    with_three_arm do
      # the MAP ROOT (no parent, no chapter) carries no triple — landed
      entry
      # the ROOT FILING (chapter, no parent) all-null — dev's 348 shape
      root_filing = entry(chapter_id: chapter_id, chapter_set_by: "model", chapter_reason: "why")
      # the ROOT FILING all-set with a non-blank reason — the NEW shape
      entry(chapter_id: chapter_id, chapter_set_by: "model", chapter_reason: "why",
            expansion_kind: "rival", expansion_set_by: "operator", expansion_reason: "the stance")
      # the DESCENT all-set — landed
      descent = entry
      entry(parent_id: descent, expansion_kind: "aspect", expansion_set_by: "model",
            expansion_reason: "why")
      assert_equal 5, conn[:frontier_entries].where(quest_id: @quest_id).count,
                   "every partition arm admits its own shape"

      # a partial triple is unrepresentable on EVERY shape
      assert_raises(Sequel::CheckConstraintViolation, "root filing, kind only") do
        conn.transaction(savepoint: true) { entry(chapter_id: chapter_id, expansion_kind: "aspect") }
      end
      assert_raises(Sequel::CheckConstraintViolation, "root filing, kind+setter, no reason") do
        conn.transaction(savepoint: true) do
          entry(chapter_id: chapter_id, expansion_kind: "aspect", expansion_set_by: "model")
        end
      end
      assert_raises(Sequel::CheckConstraintViolation, "root filing, blank reason") do
        conn.transaction(savepoint: true) do
          entry(chapter_id: chapter_id, expansion_kind: "aspect", expansion_set_by: "model",
                expansion_reason: "   ")
        end
      end
      assert_raises(Sequel::CheckConstraintViolation, "descent, partial") do
        conn.transaction(savepoint: true) { entry(parent_id: root_filing, expansion_kind: "aspect") }
      end
      assert_raises(Sequel::CheckConstraintViolation, "map root, any triple") do
        conn.transaction(savepoint: true) do
          entry(expansion_kind: "aspect", expansion_set_by: "model", expansion_reason: "why")
        end
      end
    end
  end

  def test_the_three_arm_def_is_verbatim_in_the_dump_and_the_name_is_unchanged
    sql = File.read(File.join(repo_root, "config", "db", "structure.sql"))
    assert_includes sql, "('20261213100000_root_filing_stance.rb'),",
                    "the dump carries the migration's row (no longer the dump's LAST row — " \
                    "I60 `first-try-tools` lands 44 and 45 after it)"
    assert_includes sql, "('20261214100000_search_results_ledger.rb'),",
                    "I60's ledger row is no longer the dump's LAST row — " \
                    "I61 `section-drafts` lands 46 after it"
    assert_includes sql, "('20261215090000_section_drafts.rb'),",
                    "I61's section_drafts migration is no longer the dump's LAST row — " \
                    "I64 `section-review` lands 47 after it"
    assert_includes sql, "('20261216090000_section_defects.rb'),",
                    "I64's section_defects migration is no longer the dump's LAST row — " \
                    "I65 `ladder-assembly` lands 48 after it"
    assert_includes sql, "('20261217090000_ladder_assembly.rb'),",
                    "I65's ladder_assembly migration is no longer the dump's LAST row — " \
                    "I66 `continuous-acceptance` lands 49 after it (I66 §G6: the dump's last row → 49)"
    assert_includes sql, "('20261218090000_section_loop.rb');",
                    "I66's section_loop migration is the dump's LAST row"
    defn = constraint_def("ck_frontier_expansion_provenance", "frontier_entries")
    assert_match(/parent_id IS NULL\) AND \(chapter_id IS NOT NULL\).*expansion_reason ~ '\\S'/, defn,
                 "the root-filing arm: chapter SET with the all-set triple and a non-blank reason")
    assert_equal 2, defn.scan(/OR \(/).size, "two joins — three arms"
    %w[(parent_id IS NULL AND expansion_kind IS NULL AND expansion_set_by IS NULL AND expansion_reason IS NULL)
       (parent_id IS NULL AND chapter_id IS NOT NULL AND expansion_kind IS NOT NULL)
       (parent_id IS NOT NULL AND expansion_kind IS NOT NULL)].each do |arm|
      assert_includes defn, arm[1..], "the arm stands verbatim: #{arm[1, 60]}…"
    end
  end

  def test_the_down_refuses_loudly_while_a_root_filing_carries_a_triple
    conn.transaction do
      conn.run(KquestRootFilingStance::DDL_DOWN_REFUSAL)
      conn.run(KquestRootFilingStance::DDL_DOWN)
      conn.run(KquestRootFilingStance::DDL_UP)
      entry(chapter_id: chapter_id, chapter_set_by: "model", chapter_reason: "why",
            expansion_kind: "aspect", expansion_set_by: "model", expansion_reason: "why")
      error = assert_raises(Sequel::DatabaseError) { conn.run(KquestRootFilingStance::DDL_DOWN_REFUSAL) }
      assert_includes error.message, "ROOT-FILING-STANCE-DOWN-REFUSED"
      assert_match(/1 root filing\(s\) carry an expansion stance/, error.message)
      raise Sequel::Rollback
    end
  end

  def test_the_down_restores_the_base_two_arm_check_byte_exactly
    base_def = `git -C #{repo_root} show d2a71d7:config/db/structure.sql`
               .lines.find { |l| l.include?("CONSTRAINT ck_frontier_expansion_provenance CHECK") }
               .split("CHECK ", 2).then { |parts| "CHECK #{parts.last.strip.sub(/,\z/, '')}" }
    conn.transaction do
      conn.run(KquestRootFilingStance::DDL_DOWN_REFUSAL) # nothing stanced → no refusal
      conn.run(KquestRootFilingStance::DDL_DOWN)
      assert_equal base_def,
                   constraint_def("ck_frontier_expansion_provenance", "frontier_entries"),
                   "the base's two-arm CHECK, restored byte-exactly (the base dump's own def)"
      raise Sequel::Rollback
    end
  end

  def test_devs_triple_null_root_filings_stay_legal_under_the_three_arms
    # the measured dev shape: root filings are ALL triple-NULL (§G5) — the
    # widened CHECK admits them by its first arm without touching a row.
    with_three_arm do
      25.times do
        entry(chapter_id: chapter_id, chapter_set_by: "model", chapter_reason: "why")
      end
      assert_equal 25, conn[:frontier_entries].where(quest_id: @quest_id).count,
                   "25 triple-NULL root filings (the dev census's shape, sampled) survive the widening"
    end
  end
end

Minitest.after_run { puts "STOP_DIAL_SCHEMA_OK" }

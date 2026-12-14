# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
# The migrations' own constants — required, never copied (§S3). `Sequel.migration`
# at each file's foot is a no-op here; the modules are the point. The I56
# `stop_dial_exits` migration is RETIRED with the retired transition table it
# widened (the I68 cutover drops the table), so its constants leave with it.
require_relative "../../config/db/migrate/20261213100000_root_filing_stance"
require_relative "../../config/db/migrate/20261217090000_ladder_assembly"

# THE SCHEMA IS THE LAW, AND THE MIGRATION IS HONEST GOING DOWN (I56
# `stop-dial-conformance`; Spec §S1.5, §S6, AC5), RE-POINTED AT THE I68
# CUTOVER: the retired transition table and its exit-label CHECK are
# GONE — the forty-five exit labels' law is `Kquest::Routing::Vocabulary::
# EXIT_LABELS` CODE, in the landed order, and this file pins it (the CHECK's
# landed ORDER survives as code). The retired table's own proofs (the
# widened CHECK's 45 labels, the refusal of an unknown label, and the honest
# down/up over the table) leave WITH the table.
#
# `hanami db prepare` from a seeded database proves only the happy path; it
# never runs `down` at all. This file still proves the frontier stance
# migration's honest `down` (I56's migration 43 — NOT routing): it drives
# `KquestRootFilingStance`'s OWN `DDL_UP`/`DDL_DOWN_REFUSAL`/`DDL_DOWN`
# constants inside a rolled-back transaction (the
# `report_baselines_migration_test` pattern — a lane that edited the migration
# cannot pass by also editing a transcription here).
#
# Migration 43 re-creates `ck_frontier_expansion_provenance` with THREE arms:
# a map root cannot carry a triple; a root filing (chapter, no parent) carries
# all-null or all-set with a non-blank reason; a descent carries all-set. Its
# `down` refuses loudly while any root filing carries a triple and, with none,
# restores the base's two-arm CHECK byte-exactly.
class StopDialSchemaTest < Minitest::Test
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

  def constraint_def(name, table)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ? AND conrelid = ?::regclass",
               name, table).first&.fetch(:def)
  end

  # ── the exit-label vocabulary, as code (the retired table's CHECK) ────

  def test_the_exit_label_vocabulary_is_code_in_the_landed_order
    labels = Kquest::Routing::Vocabulary::EXIT_LABELS
    # the retired table's exit-label CHECK, as code — the landed ORDER survives
    assert_equal(45, labels.size,
                 "the base's 28 + I47's two + I56's two + I64's seven + I65's seven + section-loop")
    assert_equal(%w[theta-band-handoff map-promote], labels[26, 2],
                 "I47's two, in their landed order (the base 28's tail)")
    assert_equal(%w[map-empty-exit staged-wait], labels[28, 2],
                 "I56's two, in their landed place")
    assert_equal(%w[section-review-rearm section-escalate section-revise section-review-return
                    section-review-recheck section-revise-reenter section-review-enter],
                 labels[30, 7], "I64's seven, in their landed place")
    assert_equal(KquestLadderAssembly::LADDER_EXIT_LABELS, labels[37, 7],
                 "I65's seven stay in their landed place — the migrations' own constant, " \
                 "required never copied (§S3)")
    assert_equal(%w[section-loop], labels.last(1),
                 "I66's ONE label appends last — a CHECK is widened, never narrowed")
    assert_equal(KquestLadderAssembly::PRE_LADDER_EXIT_LABELS.first(26), labels.first(26),
                 "the base's 26 precede every widening in the same order (the ladder " \
                 "migration's own pre-list)")
    assert_equal(7, KquestLadderAssembly::LADDER_EXIT_LABELS.size,
                 "the ladder migration's own seven")
    assert_operator(labels.index("theta-band-handoff"), :<, labels.index("map-empty-exit"),
                    "I47's pair precede I56's pair — the widening order is load-bearing")
  end

  # The widened labels stay LIVE: each widening's labels are still some
  # landed rule's exit (the CHECK's lists were the rules' own vocabulary),
  # and I66's and the remediate block's carriers are pinned at their landed
  # ordinals.
  def test_the_widened_labels_are_still_live_rule_exits
    {
      "theta-band-handoff" => 9, "map-promote" => 4,
      "map-empty-exit" => 5, "staged-wait" => 5
    }.each do |label, count|
      assert_includes(Kquest::Routing::Vocabulary::EXIT_LABELS, label,
                      "#{label} is in the vocabulary")
      assert_equal(count, Kquest::Routing::RULES.count { |r| r.exit == label },
                   "#{label}: #{count} live rules carry the widened label")
    end
    assert_equal("section-loop", Kquest::Routing::RULES.find { |r| r.ordinal == 80 }.exit,
                 "I66's label is rule 80's exit — the loop's return row")
    assert_equal("remediated-return", Kquest::Routing::RULES.find { |r| r.ordinal == 99 }.exit,
                 "the remediated-return label is rule 99's exit")
    assert_equal("rework-pause", Kquest::Routing::RULES.find { |r| r.ordinal == 93 }.exit,
                 "row 93 is LIVE as the rework pause (I68-R1 — the cutover's own ruling)")
    assert_equal(45, Kquest::Routing::Vocabulary::EXIT_LABELS.uniq.size,
                 "no duplicate label — a CHECK list never repeats")
  end

  # I56's ORDER LAW, per band: the staged-wait pause precedes the map-empty
  # terminus at every drained band — a staged row blocks a TERMINUS, never
  # work (the stop dial and the terminus axis are orthogonal).
  def test_the_staged_wait_precedes_the_map_empty_terminus_at_every_band
    %w[settle corroborate explore survey].each do |band|
      staged = Kquest::Routing::RULES.find { |r| r.from == band && r.exit == "staged-wait" }
      terminus = Kquest::Routing::RULES.find { |r| r.from == band && r.exit == "map-empty-exit" }
      assert_operator(staged.ordinal, :<, terminus.ordinal,
                      "#{band}: a staged row blocks a terminus, never work (I56's order)")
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
      # the partition's companion laws: each arm's own shape, counted — the
      # descent's own row is triple-free too (the first arm admits it; only
      # its CHILD carries the descent arm's triple)
      assert_equal(2, conn[:frontier_entries].where(quest_id: @quest_id, parent_id: nil,
                                                    chapter_id: nil, expansion_kind: nil).count,
                   "the first arm: the map root AND the descent's own row, both triple-free")
      assert_equal(2, conn[:frontier_entries].where(quest_id: @quest_id, parent_id: nil)
                         .exclude(chapter_id: nil).count,
                   "the root-filing arm: the all-null and the all-set root filings")
      assert_equal(1, conn[:frontier_entries].where(quest_id: @quest_id).exclude(parent_id: nil).count,
                   "the descent arm: the child row the descent spawned")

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
    assert_includes sql, "('20261219090000_retire_routing_tables.rb');",
                    "I68's retire_routing_tables migration is the dump's LAST row (the routing " \
                    "tables' own retirement follows I66's section_loop)"
    defn = constraint_def("ck_frontier_expansion_provenance", "frontier_entries")
    assert_includes sql, "CONSTRAINT ck_frontier_expansion_provenance CHECK",
                    "the three-arm CHECK is in the committed dump"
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

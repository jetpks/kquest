# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"

# THE PROPOSAL UNIT'S DDL (I50 `proposal-unit`; AC1). One migration
# (`20261209090000_proposal_unit.rb`) makes a proposal a ROW in BOTH tables it
# can become: `chapters.state` gains `proposed` (a root), `frontier_entries.state`
# gains `proposed` (a question, root-level or a descent), `chapters` gains the
# root-edge stance triple, and `ck_frontier_closure_pair` learns the staged arm.
#
# THE LAW THIS FILE KEEPS: every CHECK is read from the CATALOG
# (`pg_constraint` / `information_schema`) and exercised with a direct INSERT —
# never read back out of the migration's own text, which a migration could
# always agree with itself about. And the `down` is proved BOTH WAYS inside a
# transaction that is rolled back: it must REFUSE LOUDLY while a staged row
# exists (a rollback cannot decide whether a staged row was accepted, and must
# not silently mint one) and it must restore the base's three re-created CHECK
# definitions BYTE-EXACTLY when none does.
class ProposalSchemaTest < Minitest::Test
  MIGRATION = "20261209090000_proposal_unit.rb".freeze
  BASE = "a64faa4".freeze

  # The three CHECKs this migration RE-CREATES (they exist at the base with a
  # narrower body) and the three it CREATES (they die with their columns).
  RECREATED = %w[ck_chapters_state ck_frontier_state ck_frontier_closure_pair].freeze
  CREATED = %w[ck_chapters_expansion_kind ck_chapters_expansion_set_by
               ck_chapters_expansion_provenance].freeze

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

  # The migration's own SQL, executed (never asserted against) — the down arm
  # needs the bytes, and the "no back-fill" arm reads the up arm's text.
  def migration_sql(block)
    text = File.read(File.join(repo_root, "config", "db", "migrate", MIGRATION))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  def constraint_def(name)
    row = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ?",
                     name).first
    row && row[:def]
  end

  def column(table, name)
    conn.fetch("SELECT is_nullable, data_type, column_default FROM information_schema.columns " \
               "WHERE table_name = ? AND column_name = ?", table, name).first
  end

  # The base's definition of a constraint, read out of the BASE's own
  # `structure.sql` (`git show a64faa4:…`) — the byte source the `down` must
  # reproduce, never this test's transcription of it.
  def base_constraint_def(name)
    text = `git -C #{repo_root} show #{BASE}:config/db/structure.sql`
    raise "git show #{BASE}:config/db/structure.sql failed" unless $?.success?

    line = text.lines.find { |l| l =~ /^\s+CONSTRAINT #{Regexp.escape(name)} CHECK / }
    raise "no CONSTRAINT #{name} at #{BASE}" unless line

    line.strip.delete_prefix("CONSTRAINT #{name} ").sub(/,\z/, "").strip
  end

  def chapter(position:, **extra)
    ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                           position: position, **extra)
  end

  def question(need:, **extra)
    ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                            phase_id: @phase_id, need: need, **extra)
  end

  # A raw failing statement MUST ride a savepoint (test_isolation.rb: the
  # suite's transactional default would otherwise be poisoned by the abort).
  def rejected(klass = Sequel::CheckConstraintViolation)
    assert_raises(klass) { conn.transaction { yield } }
  end

  # ── the state vocabularies, read from the catalog ──────────────────────

  def test_chapters_state_admits_proposed_and_the_three_landed_values
    defn = constraint_def("ck_chapters_state")
    %w[proposed active further_work retired].each do |value|
      assert_includes defn, "'#{value}'::text", "ck_chapters_state admits #{value} (from pg_constraint)"
    end
    %w[proposed active further_work retired].each_with_index do |value, i|
      chapter(position: i + 1, state: value, title: "state #{value}")
    end
    assert_equal 4, conn[:chapters].where(quest_id: @quest_id).count
  end

  def test_chapters_state_still_refuses_anything_else
    defn = constraint_def("ck_chapters_state")
    refute_includes defn, "'staged'::text", "no fourth vocabulary word slipped in"
    rejected { chapter(position: 9, state: "staged") }
  end

  def test_frontier_state_admits_proposed_alongside_open_and_closed
    defn = constraint_def("ck_frontier_state")
    %w[proposed open closed].each { |v| assert_includes defn, "'#{v}'::text", "admits #{v}" }
    question(need: "a staged question", state: "proposed")
    question(need: "an open question")
    question(need: "a closed question", state: "closed", closed_at: Time.now, closure_type: "fetch")
    assert_equal 3, conn[:frontier_entries].where(quest_id: @quest_id).count
    rejected { question(need: "a fourth state", state: "pending") }
  end

  # ── the root-edge stance triple ────────────────────────────────────────

  def test_the_stance_triple_exists_nullable_with_no_default
    %w[expansion_kind expansion_set_by expansion_reason].each do |name|
      col = column("chapters", name)
      refute_nil col, "chapters.#{name} exists"
      assert_equal "YES", col[:is_nullable], "chapters.#{name} is nullable"
      assert_nil col[:column_default], "chapters.#{name} carries no default (§S1.2: a value never appears by itself)"
    end
  end

  def test_the_stance_provenance_is_all_null_or_all_set_with_a_non_blank_reason
    # Proved FOUR ways, plus the whitespace-only reason: the AC's list.
    all_null = chapter(position: 1, title: "no stance recorded")   # legal
    refute_nil all_null

    all_set = chapter(position: 2, title: "a recorded stance", expansion_kind: "refinement",
                      expansion_set_by: "model", expansion_reason: "splits its mover's second clause")
    refute_nil all_set

    rejected { chapter(position: 3, expansion_kind: "aspect") }
    rejected { chapter(position: 4, expansion_reason: "a why with no value") }
    rejected do
      chapter(position: 5, expansion_kind: "rival", expansion_set_by: "operator",
              expansion_reason: "   ")
    end
    rejected do
      chapter(position: 6, expansion_kind: "tangent", expansion_set_by: "model",
              expansion_reason: "not one of the three")
    end
    rejected do
      chapter(position: 7, expansion_kind: "aspect", expansion_set_by: "system",
              expansion_reason: "who set it is a person or a model")
    end
  end

  def test_the_three_new_checks_are_on_the_live_database
    CREATED.each { |name| refute_nil constraint_def(name), "#{name} is on the live database" }
  end

  # ── the closure pair's staged arm ──────────────────────────────────────

  def test_a_staged_question_carries_neither_closed_at_nor_a_closure_type
    question(need: "staged, clean", state: "proposed")
    rejected { question(need: "staged with closed_at", state: "proposed", closed_at: Time.now) }
    rejected do
      question(need: "staged with a closure type", state: "proposed", closure_type: "fetch")
    end
  end

  def test_the_open_and_closed_arms_are_byte_identical_to_the_base
    # The `open` and `closed` arms of ck_frontier_closure_pair move not at all:
    # the widened definition CONTAINS the base's definition verbatim.
    base = base_constraint_def("ck_frontier_closure_pair")
    live = constraint_def("ck_frontier_closure_pair")
    # Arm by arm: the widened definition carries each of the base's two arms as
    # the same bytes (the OR-group's outer parens are the only thing that moves).
    ["(state = 'open'::text) AND (closed_at IS NULL) AND (closure_type IS NULL)",
     "(state = 'closed'::text) AND (closed_at IS NOT NULL) AND (closure_type IS NOT NULL)"].each do |arm|
      assert_includes base, arm, "the base's arm is read from #{BASE}'s dump"
      assert_includes live, arm, "and survives the widening byte for byte"
    end
    question(need: "open, no closure")
    rejected { question(need: "open with closed_at", closed_at: Time.now) }
    question(need: "closed, fully", state: "closed", closed_at: Time.now, closure_type: "fetch")
    rejected { question(need: "closed without closed_at", state: "closed", closure_type: "fetch") }
  end

  # ── no back-fill, no default, nothing invented ─────────────────────────

  def test_the_migration_writes_no_data
    up = migration_sql(:up)
    refute_match(/\bUPDATE\b/i, up, "the migration contains no UPDATE")
    refute_match(/\bINSERT\b/i, up, "the migration inserts nothing")
    refute_match(/\bDEFAULT\b/i, up, "no new column carries a default")
  end

  def test_a_pre_arc2_shaped_chapter_still_inserts_after_the_migration
    # §2.3's null arm: every pre-arc-2 chapter reads all-null stance.
    id = chapter(position: 1, title: "What are D.J. Bernstein's rules for X?",
                 intent: "What are D.J. Bernstein's rules for X? He states four.",
                 state: "active", source: "topic_questions[0]")
    row = conn[:chapters].where(id: id).first
    assert_nil row[:expansion_kind]
    assert_nil row[:expansion_set_by]
    assert_nil row[:expansion_reason]
    assert_equal "active", row[:state]
    assert_equal "topic_questions[0]", row[:source]
  end

  # ── the honest down, both arms, inside a rolled-back transaction ───────

  def test_the_down_refuses_loudly_while_a_staged_chapter_exists
    conn.transaction(rollback: :always) do
      chapter(position: 1, title: "a staged root", state: "proposed")
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_includes err.message, "PROPOSAL-DOWN-REFUSED",
                      "the refusal is the migration's own, raised from SQL, not a column side effect"
      assert_includes err.message, "Dispose",
                      "and it names the fix (BRIEF L9): dispose of every staged row first"
    end
  end

  def test_the_down_refuses_loudly_while_a_staged_question_exists
    conn.transaction(rollback: :always) do
      question(need: "a staged question", state: "proposed")
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_includes err.message, "PROPOSAL-DOWN-REFUSED"
      assert_includes err.message, "1 staged question(s)"
    end
  end

  def test_the_down_restores_the_base_byte_exactly_and_drops_the_three_columns
    assert_equal 0, conn[:chapters].where(state: "proposed").count,
                 "the suite's teardowns leave no staged chapters behind"
    assert_equal 0, conn[:frontier_entries].where(state: "proposed").count,
                 "the suite's teardowns leave no staged questions behind"

    conn.transaction(rollback: :always) do
      conn.run(migration_sql(:down))

      RECREATED.each do |name|
        assert_equal base_constraint_def(name), constraint_def(name),
                     "#{name} is restored BYTE-EXACTLY to #{BASE}'s definition"
      end
      CREATED.each { |name| assert_nil constraint_def(name), "#{name} is dropped" }
      %w[expansion_kind expansion_set_by expansion_reason].each do |name|
        assert_nil column("chapters", name), "chapters.#{name} is dropped"
      end

      # And the base's vocabulary really is the base's: a `proposed` chapter
      # cannot exist under the restored CHECK.
      # A raw insert (the dropped columns may not be named any more).
      assert_raises(Sequel::CheckConstraintViolation) do
        conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                               title: "a staged root", state: "proposed")
      end
    end
  end

  # ── structure.sql is the dump of this migration, and a fixed point ─────

  def test_structure_sql_carries_the_migration_and_the_live_constraints
    sql = File.read(File.join(repo_root, "config", "db", "structure.sql"))
    assert_includes sql, "('20261209090000_proposal_unit.rb')",
                    "the dump carries this migration's row"
    # I52 `report-identity` landed migrations 39 and 40 (20261211090000_uuid_v7_defaults.rb,
    # 20261211100000_report_identity_handles.rb), I55 `frozen-artifact` lands 41
    # (20261212090000_report_baselines.rb) and I56 `stop-dial-conformance` lands
    # 42 and 43: this census is the dump's own company, so it moves WITH the
    # count (I51 moved it 37 → 38, I52 → 40, I55 → 41, I56 → 43). The pin is a
    # LITERAL on a growing directory by design — a silent migration is the thing it
    # forbids — so every future migration moves this line too.
    # I64 section-review re-aim: 46 → 47 — `section-defects` lands 47.
    # I65 ladder-assembly §G6 re-aim: 47 → 48 — `ladder-assembly` lands 48.
    # I66 continuous-acceptance §G6 re-aim: 48 → 49 — `continuous-acceptance` lands 49.
    assert_equal 50, Dir[File.join(repo_root, "config", "db", "migrate", "*.rb")].size,
                 "the migration census reads 50 (§AC9 + I52 §S2/§S3 + I55 §S3 + I56 §S1.5/§S6 + " \
                 "I60 `first-try-tools` 44/45 + I61 `section-drafts` 46 + I64 `section-defects` 47 + I65 `ladder-assembly` 48 + I66 `continuous-acceptance` 49 + I68 `router-cutover` 50)"
    (RECREATED + CREATED).each do |name|
      assert_includes sql, "CONSTRAINT #{name} ", "#{name} is in the dump"
    end
    # The dump's body for each re-created CHECK equals the catalog's — a dump
    # that drifted from the database would be a lie about the schema.
    RECREATED.each do |name|
      line = sql.lines.find { |l| l =~ /^\s+CONSTRAINT #{Regexp.escape(name)} CHECK / }
      assert_equal constraint_def(name), line.strip.delete_prefix("CONSTRAINT #{name} ").sub(/,\z/, "").strip,
                   "structure.sql's #{name} body IS the catalog's"
    end
  end
end

Minitest.after_run { puts "PROPOSAL_SCHEMA_OK" }

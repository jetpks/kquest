# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/pipeline_fixtures"
require_relative "../support/proposal_fixtures"
require_relative "../support/identity_fixtures"
require "digest"
require "stringio"

# THE SECTION DRAFTS TABLE (I61 `section-drafts`, AC1). One migration
# (`20261215090000_section_drafts.rb`) adds the table and NOTHING else.
#
# THE LAW THIS FILE KEEPS (the proposal_schema_test shape): every column,
# CHECK, UNIQUE index and foreign key is read from the CATALOG
# (`pg_constraint` / `information_schema` / `pg_constraint.confdeltype`) and
# exercised with a direct INSERT — never read back out of the migration's own
# text, which a migration could always agree with itself about. Each
# expected-violation insert runs inside `conn.transaction(savepoint: true)` —
# a failed insert inside a plain transactional test POISONS the test's
# transaction (every later statement dies with InFailedSqlTransaction).
#
# THE CASCADE CASE IS LANDED (R7, E20's lesson): a quest deleted with live
# draft rows, inside a transaction that is then rolled back, reads the rows
# gone INSIDE that transaction and back INSIDE it after the rollback — the
# composite CASCADE FK does the delete by construction, no fixture edit.
class SectionDraftsSchemaTest < Minitest::Test
  MIGRATION = "20261215090000_section_drafts.rb".freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "synthesis")
    @chapter_id = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: @quest_id,
                                                 position: 1, title: "the scope")
    @question_id = ProposalFixtures.question(conn, user_id: @user_id, quest_id: @quest_id,
                                                   phase_id: @phase_id, need: "the question",
                                                   chapter_id: @chapter_id)
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── the catalogue ───────────────────────────────────────────────────────

  def columns
    @columns ||= conn.fetch(
      "SELECT column_name, data_type, is_nullable, column_default FROM information_schema.columns " \
      "WHERE table_schema = 'public' AND table_name = 'section_drafts' ORDER BY ordinal_position"
    ).to_a.each_with_object({}) { |r, h| h[r[:column_name]] = r }
  end

  def constraint_def(name)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ?",
               name).first&.fetch(:def)
  end

  def constraint_type(name)
    # 'c' = CHECK, 'u' = UNIQUE, 'f' = FOREIGN KEY (pg_constraint.contype).
    conn.fetch("SELECT contype FROM pg_constraint WHERE conname = ?", name).first&.fetch(:contype)
  end

  def fk_delete_action(name)
    conn.fetch("SELECT confdeltype FROM pg_constraint WHERE conname = ?", name).first&.fetch(:confdeltype)
  end

  # A draft row with the least the CHECKs allow (the caller overrides).
  def insert_draft(overrides = {})
    conn[:section_drafts].insert(
      {user_id: @user_id, quest_id: @quest_id, section_question_id: @question_id,
       deliverable: "the prose that binds", revision: 1}.merge(overrides)
    )
  end

  def draft_count
    conn[:section_drafts].where(quest_id: @quest_id).count
  end

  # ── AC1. the table ──────────────────────────────────────────────────────

  def test_the_table_carries_the_columns_of_the_design
    {
      "id" => "uuid", "user_id" => "uuid", "quest_id" => "uuid",
      "section_question_id" => "uuid", "section_chapter_id" => "uuid", "stage_key" => "text",
      "deliverable" => "text", "working" => "text", "revision" => "integer",
      "accepted_at" => "timestamp with time zone", "bound_version_id" => "text",
      "created_session_id" => "uuid", "created_at" => "timestamp with time zone",
      "updated_at" => "timestamp with time zone"
    }.each do |name, type|
      assert_equal type, columns.fetch(name)&.fetch(:data_type),
                   "section_drafts.#{name} is #{type} (read from the catalogue)"
    end
  end

  def test_the_identity_columns_are_nullable_and_the_regions_are_as_designed
    assert_equal "YES", columns.fetch("section_question_id")[:is_nullable]
    assert_equal "YES", columns.fetch("section_chapter_id")[:is_nullable]
    assert_equal "YES", columns.fetch("stage_key")[:is_nullable]
    assert_equal "NO", columns.fetch("deliverable")[:is_nullable]
    assert_equal "YES", columns.fetch("working")[:is_nullable]
    assert_equal "''", columns.fetch("deliverable")[:column_default].delete_suffix("::text"),
                 "deliverable defaults to the empty string"
    assert_equal "YES", columns.fetch("created_session_id")[:is_nullable],
                 "created_session_id is NULLABLE (R7's correction — no SET NULL in the house)"
    assert_equal "YES", columns.fetch("accepted_at")[:is_nullable]
  end

  def test_exactly_one_identity_is_non_null_and_a_stage_key_is_non_blank
    assert_equal "c", constraint_type("ck_section_drafts_one_identity")
    assert_match(/section_question_id.*section_chapter_id.*stage_key.*= 1/m,
                 constraint_def("ck_section_drafts_one_identity"),
                 "the CHECK names all three identity columns and demands exactly one")
    # two identities → refused
    assert_raises(Sequel::CheckConstraintViolation, "two identities refused") do
      conn.transaction(savepoint: true) do
        insert_draft(section_chapter_id: @chapter_id)
      end
    end
    # no identity → refused
    assert_raises(Sequel::CheckConstraintViolation, "no identity refused") do
      conn.transaction(savepoint: true) do
        insert_draft(section_question_id: nil)
      end
    end
    # a blank stage_key → refused
    assert_raises(Sequel::CheckConstraintViolation, "a blank stage_key refused") do
      conn.transaction(savepoint: true) do
        insert_draft(section_question_id: nil, stage_key: "   ")
      end
    end
    assert_equal 0, draft_count, "every refused insert created nothing"
  end

  def test_at_least_one_region_must_carry_non_blank_text
    assert_equal "c", constraint_type("ck_section_drafts_region")
    assert_raises(Sequel::CheckConstraintViolation, "both regions blank refused") do
      conn.transaction(savepoint: true) do
        insert_draft(deliverable: "  ", working: nil)
      end
    end
    assert_equal 0, draft_count, "the refused insert created nothing"
    # a working-only row is legal (the container alone is a draft)
    insert_draft(deliverable: "", working: "notes only, never bound")
    assert_equal 1, draft_count
  end

  def test_revision_is_at_least_one
    assert_raises(Sequel::CheckConstraintViolation, "revision 0 refused") do
      conn.transaction(savepoint: true) do
        insert_draft(revision: 0)
      end
    end
    assert_equal 0, draft_count, "the refused insert created nothing"
  end

  # I64 section-review re-aim (§G6): the no-accept CHECK is DROPPED by
  # I64's migration — `accepted_at` is writable and the loop's tool writes
  # it; the acceptance law is the binding one (I64 §S2.6, D10).
  def test_accepted_at_is_writable_the_no_accept_check_is_dropped
    assert_nil constraint_type("ck_section_drafts_unaccepted"),
               "ck_section_drafts_unaccepted is gone (I64 drops it)"
    insert_draft(accepted_at: Time.now)
    assert_equal 1, draft_count, "an accepted draft lands — ENTRY 2 owns acceptance"
  end

  def test_the_three_unique_indexes_key_the_quest_identity_pairs
    {
      "uq_section_drafts_quest_question" => "(quest_id, section_question_id)",
      "uq_section_drafts_quest_chapter" => "(quest_id, section_chapter_id)",
      "uq_section_drafts_quest_stage" => "(quest_id, stage_key)"
    }.each do |name, body|
      assert_equal "u", constraint_type(name), "#{name} is a UNIQUE constraint"
      assert_equal "UNIQUE #{body}", constraint_def(name), "#{name} keys #{body}"
    end
    # NULLs are distinct in a UNIQUE index: many question-keyed rows coexist
    # with many stage_key rows.
    insert_draft(stage_key: nil)
    insert_draft(section_question_id: nil, stage_key: "free-form key")
    assert_equal 2, draft_count, "NULLs are distinct — both rows stand"
  end

  def test_the_foreign_keys_are_exactly_five_with_the_ruled_delete_actions
    names = conn.fetch(
      "SELECT conname FROM pg_constraint WHERE conrelid = 'section_drafts'::regclass " \
      "AND contype = 'f' ORDER BY conname"
    ).map { |r| r[:conname] }
    assert_equal %w[fk_section_drafts_bound_version fk_section_drafts_chapter
                    fk_section_drafts_quest fk_section_drafts_question
                    fk_section_drafts_session], names,
                 "exactly the five composite FKs of R7"
    {
      "fk_section_drafts_quest" =>
        "FOREIGN KEY (quest_id, user_id) REFERENCES quests(id, user_id) ON DELETE CASCADE",
      "fk_section_drafts_question" =>
        "FOREIGN KEY (section_question_id, quest_id) REFERENCES frontier_entries(id, quest_id) ON DELETE CASCADE",
      "fk_section_drafts_chapter" =>
        "FOREIGN KEY (section_chapter_id, quest_id) REFERENCES chapters(id, quest_id) ON DELETE CASCADE",
      "fk_section_drafts_session" =>
        "FOREIGN KEY (created_session_id, quest_id) REFERENCES sessions(id, quest_id)",
      "fk_section_drafts_bound_version" =>
        "FOREIGN KEY (bound_version_id, quest_id) REFERENCES report_versions(id, quest_id)"
    }.each do |name, defn|
      assert_equal defn, constraint_def(name), "#{name} is the house composite shape"
    end
    # The delete actions: CASCADE on the three identity/tenant FKs, NO ACTION
    # on the two history FKs ('a' = no action; 'n' would be SET NULL).
    assert_equal "c", fk_delete_action("fk_section_drafts_quest")
    assert_equal "c", fk_delete_action("fk_section_drafts_question")
    assert_equal "c", fk_delete_action("fk_section_drafts_chapter")
    assert_equal "a", fk_delete_action("fk_section_drafts_session")
    assert_equal "a", fk_delete_action("fk_section_drafts_bound_version")
  end

  def test_the_schema_holds_zero_set_null_actions_as_landed
    setnull = conn.fetch(
      "SELECT count(*) AS n FROM pg_constraint WHERE contype = 'f' " \
      "AND (confdeltype = 'n' OR confupdtype = 'n')"
    ).first[:n]
    assert_equal 0, setnull, "the schema holds ZERO ON DELETE/UPDATE SET NULL actions (R7)"
  end

  def test_the_composite_fk_refuses_another_tenants_row
    # A section_question_id from ANOTHER quest of the same user: the
    # (section_question_id, quest_id) pair has no frontier_entries match.
    other_quest = conn[:quests].insert(
      user_id: @user_id, topic: "another quest", handle: IdentityFixtures.handle(:quest),
      web_call_budget: 1, token_budget: 1, spend_budget_usd: 1.0
    )
    other_phase = conn[:phases].insert(user_id: @user_id, quest_id: other_quest, kind: "synthesis")
    other_question = ProposalFixtures.question(conn, user_id: @user_id, quest_id: other_quest,
                                                     phase_id: other_phase, need: "not this quest's")
    assert_raises(Sequel::ForeignKeyConstraintViolation,
                  "a draft cannot point at another quest's question (same-quest is the DB's)") do
      conn.transaction(savepoint: true) do
        insert_draft(section_question_id: other_question)
      end
    end
    assert_equal 0, draft_count, "the refused insert created nothing"
  end

  # ── the cascade case (R7), LANDED ───────────────────────────────────────

  def test_a_quest_delete_removes_its_drafts_inside_a_rolled_back_transaction
    # A MINIMAL quest whose only dependents are its drafts (the phases/frontier
    # rows of the tenancy carry their own no-action quest FKs): placed and
    # unplaced both ride the quest cascade.
    quest = conn[:quests].insert(
      user_id: @user_id, topic: "the cascade quest", handle: IdentityFixtures.handle(:quest),
      web_call_budget: 1, token_budget: 1, spend_budget_usd: 1.0
    )
    phase = conn[:phases].insert(user_id: @user_id, quest_id: quest, kind: "synthesis")
    chapter = ProposalFixtures.chapter(conn, user_id: @user_id, quest_id: quest,
                                             position: 1, title: "the cascade scope")
    question = ProposalFixtures.question(conn, user_id: @user_id, quest_id: quest,
                                               phase_id: phase, need: "the cascade question",
                                               chapter_id: chapter)
    conn[:section_drafts].insert(user_id: @user_id, quest_id: quest,
                                 section_question_id: question,
                                 deliverable: "the prose that binds", revision: 1)
    conn[:section_drafts].insert(user_id: @user_id, quest_id: quest, section_question_id: nil,
                                 stage_key: "unplaced key", working: "notes", revision: 1)
    assert_equal 2, conn[:section_drafts].where(quest_id: quest).count

    conn.transaction do
      # The QUESTION delete first: the placed draft rides
      # fk_section_drafts_question's cascade (the identity IS its row).
      conn[:frontier_entries].where(id: question).delete
      assert_equal 1, conn[:section_drafts].where(quest_id: quest).count,
                   "the placed draft cascaded away with its question"
      # Then the quest: the stage_key draft rides fk_section_drafts_quest's.
      conn[:phases].where(quest_id: quest).delete
      conn[:chapters].where(quest_id: quest).delete
      conn[:quests].where(id: quest).delete
      assert_equal 0, conn[:section_drafts].where(quest_id: quest).count,
                   "the cascade removed the quest's drafts INSIDE the deleting transaction"
      raise Sequel::Rollback
    end
    assert_equal 2, conn[:section_drafts].where(quest_id: quest).count,
                 "the rollback restores everything — the rows were only ever deleted in-transaction"
  end

  # ── the honest down ─────────────────────────────────────────────────────

  def test_the_down_refuses_loudly_while_a_row_exists_and_drops_when_none_does
    require_relative "../../config/db/migrate/#{MIGRATION.delete_suffix('.rb')}"
    # the I64 migration's constants load with it (the dependent table's down)
    require_relative "../../config/db/migrate/20261216090000_section_defects"
    require_relative "../../config/db/migrate/20261217090000_ladder_assembly"
    require_relative "../../config/db/migrate/20261218090000_section_loop"
    # The refusal arm (rollback: :always — the proposal_schema_test shape).
    insert_draft
    conn.transaction(rollback: :always) do
      err = assert_raises(Sequel::DatabaseError,
                          "the down refuses loudly while a draft row exists") do
        conn.run KquestSectionDrafts::DDL_DOWN_REFUSAL
      end
      assert_includes err.message, "SECTION-DRAFTS-DOWN-REFUSED"
    end
    assert_equal 1, draft_count, "the refusal dropped nothing and created nothing"

    # With no rows the down runs and is exact; the replay restores the table.
    # I64 section-review re-aim (§G6): the I64 migration's DEPENDENT table
    # drops first — a rollback unwinds I64 before I61, and the I64 table's
    # FK pins the drafts restore (PG::DependentObjectsStillExist otherwise).
    conn[:section_defects].delete
    conn[:section_drafts].delete
    conn.transaction(rollback: :always) do
      # I65's DOWN runs FIRST (a rollback unwinds I65 before I64): the
      # seeded ladder-labelled transition rows are the data decision a
      # rollback owes (the ladder's 37-label restore refuses over them) —
      # I65 ladder-assembly §G6 re-aim, cleared here inside the same
      # rolled-back transaction. I66 continuous-acceptance §G6 re-aim:
      # I66's DOWN runs before I65's (the unwind order, one entry deeper) —
      # the seeded section-loop rows cleared beside them (the ladder's
      # 37-label restore refuses over `section-loop`).
      conn[:phase_transitions].where(
        phase_kind_exit: KquestContinuousAcceptance::LOOP_EXIT_LABELS
      ).delete
      conn.run KquestContinuousAcceptance::EXIT_CHECK_DOWN_REFUSAL
      conn.run KquestContinuousAcceptance::EXIT_CHECK_DOWN
      conn[:phase_transitions].where(
        phase_kind_exit: KquestLadderAssembly::LADDER_EXIT_LABELS
      ).delete
      conn.run KquestLadderAssembly::EXIT_CHECK_DOWN_REFUSAL
      conn.run KquestLadderAssembly::EXIT_CHECK_DOWN
      # I64's DOWN runs FIRST (a rollback unwinds I64 before I61): the
      # seeded loop-labelled transition rows are the data decision a
      # rollback owes (the I64 EXIT_CHECK_DOWN refuses over them) — cleared
      # here, inside the same rolled-back transaction
      conn[:phase_transitions].where(
        phase_kind_exit: KquestSectionDefects::LOOP_EXIT_LABELS
      ).delete
      conn.run KquestSectionDefects::DDL_DOWN_REFUSAL
      conn.run KquestSectionDefects::EXIT_CHECK_DOWN_REFUSAL
      conn.run KquestSectionDefects::DDL_DOWN
      conn.run KquestSectionDefects::EXIT_CHECK_DOWN
      # …then the I61 down is unblocked (section_defects is gone)
      conn.run KquestSectionDrafts::DDL_DOWN_REFUSAL
      conn.run KquestSectionDrafts::DDL_DOWN
      assert_nil conn.fetch(
        "SELECT to_regclass('public.section_drafts') AS t"
      ).first[:t], "the table is gone"
      # the replay: I61 up, then I64 up, then I66's up re-derives the
      # migrated state (the replay, one entry deeper)
      conn.run KquestSectionDrafts::DDL_UP
      conn.run KquestSectionDefects::DDL_UP
      conn.run KquestSectionDefects::EXIT_CHECK_UP
      conn.run KquestContinuousAcceptance::EXIT_CHECK_UP
    end
    assert_equal 0, draft_count, "the replay restored an empty table"
  end
end

Minitest.after_run { puts "SECTION_SCHEMA_OK" }

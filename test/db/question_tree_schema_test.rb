# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# THE QUESTION TREE'S DDL (I48 `question-tree`; BRIEF §3, §5, §6 L20; AC1/AC2).
# The ONE migration (`20261208090000_question_tree.rb`) makes a question able
# to hang off a QUESTION: `claim_id` becomes nullable, `parent_id` + the
# expansion stance triple arrive with their CHECKs, `v_frontier_open` becomes a
# LEFT JOIN (a claim-less question stays on the frontier) and `v_question` is
# the one derived tree read. Proved on the LIVE database, each CHECK with a
# direct insert, and — inside a ROLLED-BACK transaction — the migration's
# HONEST `down`: it restores the base's views and drops the columns and the
# CHECKs, and it REFUSES LOUDLY (`claim_id SET NOT NULL`) while a claim-less
# question exists, because a rollback cannot invent the claim the data never
# had.
#
# `chapters` is NOT touched: a chapter is a ROOT (BRIEF §3, L20; §G4). This
# file proves there is no `chapters.parent_id` and no `questions` table, so a
# second tree can never be built behind this one.
class QuestionTreeSchemaTest < Minitest::Test
  MIGRATION = "20261208090000_question_tree.rb".freeze
  CHECK_NAMES = %w[ck_frontier_parent_not_self ck_frontier_parent_exclusive
                   ck_frontier_expansion_kind ck_frontier_expansion_set_by
                   ck_frontier_expansion_provenance].freeze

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

  def migration_sql(block)
    text = File.read(File.join(repo_root, "config", "db", "migrate", MIGRATION))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  def column(table, name)
    conn.fetch("SELECT is_nullable, data_type FROM information_schema.columns " \
               "WHERE table_name = ? AND column_name = ?", table, name).first
  end

  def constraint_def(name)
    row = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ?",
                     name).first
    row && row[:def]
  end

  def question(need:, claim_id: :none, parent_id: nil, chapter_id: nil, state: "open",
               expansion_kind: nil, expansion_set_by: nil, expansion_reason: nil,
               quest_id: @quest_id, phase_id: @phase_id)
    row = {user_id: @user_id, quest_id: quest_id, need: need, uncertainty: 3, relevance: 3,
           state: state, spawned_by_phase_id: phase_id, parent_id: parent_id,
           expansion_kind: expansion_kind, expansion_set_by: expansion_set_by,
           expansion_reason: expansion_reason}
    row[:claim_id] = claim_id unless claim_id == :none
    row[:chapter_id] = chapter_id if chapter_id
    row[:chapter_set_by] = "model" if chapter_id
    conn[:frontier_entries].insert(row)
  end

  # A raw failing statement MUST ride a savepoint (test_isolation.rb: the
  # suite's transactional default would otherwise be poisoned by the abort).
  def rejected(klass)
    assert_raises(klass) { conn.transaction { yield } }
  end

  def claim(seq: 1, text: "a claim")
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: @quest_id, seq: seq, text: text)
  end

  # ── the live shape ─────────────────────────────────────────────────────

  def test_claim_id_is_nullable_and_the_tree_columns_exist
    assert_equal "YES", column("frontier_entries", "claim_id")[:is_nullable],
                 "a question may have no subject claim (BRIEF §3)"
    %w[parent_id expansion_kind expansion_set_by expansion_reason].each do |name|
      refute_nil column("frontier_entries", name), "frontier_entries.#{name} exists"
    end
  end

  def test_the_parent_fk_is_quest_scoped_and_the_five_checks_stand
    assert_includes constraint_def("fk_frontier_parent").to_s, "FOREIGN KEY (parent_id, quest_id)",
                    "the parent is a question of the SAME quest (the house tenancy law)"
    CHECK_NAMES.each { |name| refute_nil constraint_def(name), "#{name} is on the live database" }
    refute_nil constraint_def("uq_frontier_id_quest"), "the FK's unique target"
  end

  def test_a_question_may_have_no_claim_and_the_claim_relative_laws_still_hold
    id = question(need: "a claim-less question")
    refute_nil id
    assert_nil conn[:frontier_entries].where(id: id).first[:claim_id]

    claim_id = claim(seq: 1)
    question(need: "a claim-bearing question", claim_id: claim_id)
    # uq_frontier_open_per_claim still bites where a claim exists.
    err = rejected(Sequel::UniqueConstraintViolation) do
      question(need: "a second open one on the same claim", claim_id: claim_id)
    end
    assert_match(/uq_frontier_open_per_claim/, err.message)
  end

  def test_uq_frontier_need_is_the_dedup_law_that_remains
    question(need: "the same need")
    err = rejected(Sequel::UniqueConstraintViolation) do
      question(need: "the same need") # claim-less too
    end
    assert_match(/uq_frontier_need/, err.message)
  end

  def test_chapters_is_byte_identical_in_shape_and_no_questions_table_exists
    assert_nil column("chapters", "parent_id"),
               "a chapter is a ROOT — the tree edge lives on the question row only (BRIEF §3, L20)"
    assert_nil conn.fetch("SELECT to_regclass('public.questions') AS t").first[:t],
               "no `questions` table: the row IS the question row (§7.2)"
  end

  def test_v_frontier_open_is_a_left_join_so_a_claim_less_question_is_on_the_frontier
    id = question(need: "a claim-less open question")
    row = conn[:v_frontier_open].where(entry_id: id).first
    refute_nil row, "the claim-less question is on the open frontier (the LEFT JOIN)"
    assert_nil row[:claim_seq], "and its claim_seq is NULL, not a dropped row"
  end

  def test_v_question_derives_the_position_depth_and_the_inherited_root
    chapter_id = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                        title: "the root chapter", state: "active")
    root = question(need: "the root question", chapter_id: chapter_id)
    kid = question(need: "the child question", parent_id: root, expansion_kind: "refinement",
                   expansion_set_by: "model", expansion_reason: "the parent's answer turns on it")
    map_root = question(need: "a map question")

    root_row = conn[:v_question].where(id: root).first
    kid_row = conn[:v_question].where(id: kid).first
    map_row = conn[:v_question].where(id: map_root).first

    assert_equal 1, root_row[:depth], "beside its chapter is depth 1"
    assert_equal 1, root_row[:root_chapter_position]
    assert_equal 2, kid_row[:depth], "a child of a filed root is depth 2"
    assert_equal root_row[:root_chapter_position], kid_row[:root_chapter_position],
                 "the descent INHERITS its branch's chapter (never a stored copy)"
    assert_equal root_row[:question_seq], kid_row[:parent_seq]
    assert_equal root_row[:question_seq], kid_row[:root_seq]
    assert_equal "refinement", kid_row[:expansion_kind]
    assert_equal 0, map_row[:depth], "the map's own top-level question is depth 0"
    assert_nil map_row[:root_chapter_id]
  end

  # ── each CHECK bites, with a direct insert ─────────────────────────────

  def test_both_parents_are_unrepresentable
    chapter_id = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                        title: "c", state: "active")
    root = question(need: "a root")
    err = rejected(Sequel::CheckConstraintViolation) do
      question(need: "under a parent AND beside a chapter", parent_id: root, chapter_id: chapter_id,
               expansion_kind: "aspect", expansion_set_by: "model", expansion_reason: "why")
    end
    assert_match(/ck_frontier_parent_exclusive/, err.message)
  end

  # I56 `stop-dial-conformance` (§S6): the two-arm law narrowed to the MAP
  # ROOT — the shape with neither parent nor chapter. A ROOT FILING
  # (chapter_id SET, parent_id NULL) now carries the triple all-set with a
  # non-blank reason, exactly the `parent_id IS NOT NULL` arm's form
  # (migration 43's third arm); a map root is still refused one.
  def test_a_stance_without_a_parent_or_chapter_is_unrepresentable
    err = rejected(Sequel::CheckConstraintViolation) do
      question(need: "a stance with no parent and no chapter", expansion_kind: "aspect",
               expansion_set_by: "model", expansion_reason: "why")
    end
    assert_match(/ck_frontier_expansion_provenance/, err.message)
  end

  def test_a_root_filing_now_carries_the_stance_it_chose
    chapter_id = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                                        title: "c", state: "active")
    id = question(need: "a stanced root filing", chapter_id: chapter_id,
                  expansion_kind: "rival", expansion_set_by: "operator",
                  expansion_reason: "the mover chose a rival line")
    row = conn[:frontier_entries].where(id: id).first
    assert_equal "rival", row[:expansion_kind]
    assert_equal "operator", row[:expansion_set_by]
    assert_equal "the mover chose a rival line", row[:expansion_reason]
    assert_equal chapter_id, row[:chapter_id]
    assert_nil row[:parent_id]
  end

  def test_a_partial_triple_stays_unrepresentable_on_every_shape
    chapter_id = conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 2,
                                        title: "c2", state: "active")
    root = question(need: "a root")
    rejected(Sequel::CheckConstraintViolation) do
      question(need: "root filing, kind only", chapter_id: chapter_id, expansion_kind: "aspect")
    end
    rejected(Sequel::CheckConstraintViolation) do
      question(need: "root filing, blank reason", chapter_id: chapter_id,
               expansion_kind: "aspect", expansion_set_by: "model", expansion_reason: "   ")
    end
    rejected(Sequel::CheckConstraintViolation) do
      question(need: "descent, partial", parent_id: root, expansion_kind: "aspect")
    end
  end

  def test_a_parent_without_a_stance_is_unrepresentable
    root = question(need: "a root")
    err = rejected(Sequel::CheckConstraintViolation) do
      question(need: "a parent with no stance", parent_id: root)
    end
    assert_match(/ck_frontier_expansion_provenance/, err.message)
  end

  def test_a_blank_reason_is_unrepresentable
    root = question(need: "a root")
    err = rejected(Sequel::CheckConstraintViolation) do
      question(need: "a blank why", parent_id: root, expansion_kind: "aspect",
               expansion_set_by: "model", expansion_reason: "   ")
    end
    assert_match(/ck_frontier_expansion_provenance/, err.message)
  end

  def test_an_unknown_stance_or_author_is_unrepresentable
    root = question(need: "a root")
    err = rejected(Sequel::CheckConstraintViolation) do
      question(need: "a fourth stance", parent_id: root, expansion_kind: "variation",
               expansion_set_by: "model", expansion_reason: "why")
    end
    assert_match(/ck_frontier_expansion_kind/, err.message)

    err = rejected(Sequel::CheckConstraintViolation) do
      question(need: "an unknown author", parent_id: root, expansion_kind: "aspect",
               expansion_set_by: "committee", expansion_reason: "why")
    end
    assert_match(/ck_frontier_expansion_set_by/, err.message)
  end

  def test_a_self_parent_is_unrepresentable
    id = conn[:frontier_entries].insert(user_id: @user_id, quest_id: @quest_id, need: "self",
                                        uncertainty: 3, relevance: 3, spawned_by_phase_id: @phase_id)
    err = rejected(Sequel::CheckConstraintViolation) do
      conn[:frontier_entries].where(id: id).update(parent_id: id, expansion_kind: "aspect",
                                                   expansion_set_by: "operator",
                                                   expansion_reason: "myself")
    end
    assert_match(/ck_frontier_parent_not_self/, err.message)
  end

  def test_a_cross_quest_parent_is_unrepresentable
    other = OrchestratorFixtures.mint_tenancy(conn, topic: "another quest")
    other_phase = conn[:phases].insert(user_id: other[:user_id], quest_id: other[:quest_id],
                                       kind: "settle")
    foreign = conn[:frontier_entries].insert(user_id: other[:user_id], quest_id: other[:quest_id],
                                             need: "another quest's question", uncertainty: 3,
                                             relevance: 3, spawned_by_phase_id: other_phase)
    err = rejected(Sequel::ForeignKeyConstraintViolation) do
      question(need: "a cross-quest child", parent_id: foreign, expansion_kind: "aspect",
               expansion_set_by: "model", expansion_reason: "why")
    end
    assert_match(/fk_frontier_parent/, err.message)
  ensure
    OrchestratorFixtures.cleanup(conn, user_id: other[:user_id]) if other
  end

  # ── the honest down, inside a rolled-back transaction ──────────────────

  # I61 `section-drafts` (ruled in flight, I61): the drafts' question FK sits
  # ON uq_frontier_id_quest — the replay's down drops that UNIQUE, so the
  # dependent FK drops first; the callers' `rollback: :always` transactions
  # restore it with the rest of the schema (the report_identity_migration_test
  # precedent).
  def drop_section_drafts_question_fk
    conn.run("ALTER TABLE section_drafts DROP CONSTRAINT fk_section_drafts_question")
  end

  def test_the_down_restores_the_base_views_and_drops_the_tree_columns
    assert_equal 0, conn[:frontier_entries].where(claim_id: nil).count,
                 "the suite's teardowns leave no claim-less questions behind"

    conn.transaction(rollback: :always) do
      question(need: "a claim-bearing question", claim_id: claim(seq: 1))
      drop_section_drafts_question_fk
      conn.run(migration_sql(:down))

      assert_nil column("frontier_entries", "parent_id"), "parent_id is dropped"
      assert_nil column("frontier_entries", "expansion_kind"), "the stance triple is dropped"
      CHECK_NAMES.each { |name| assert_nil constraint_def(name), "#{name} is dropped" }
      assert_nil constraint_def("fk_frontier_parent"), "the parent FK is dropped"
      assert_nil constraint_def("uq_frontier_id_quest"), "the FK's unique target is dropped"
      assert_nil conn.fetch("SELECT to_regclass('public.v_question') AS t").first[:t],
                 "v_question is dropped"

      viewdef = conn.fetch("SELECT pg_get_viewdef('public.v_frontier_open'::regclass) AS d").first[:d]
      refute_includes viewdef, "LEFT JOIN", "the base's INNER JOIN is restored"
      assert_includes viewdef, "JOIN claims", "the claim join is back"
      assert_includes viewdef, "JOIN claims c ON (((c.id = f.claim_id)", "the INNER join shape"
      assert_equal "NO", column("frontier_entries", "claim_id")[:is_nullable],
                   "and claim_id is NOT NULL again on an empty-of-claim-less-questions database"
    end
  end

  def test_the_down_refuses_loudly_while_a_claim_less_question_exists
    conn.transaction(rollback: :always) do
      question(need: "a question that never had a claim")
      drop_section_drafts_question_fk
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/column "claim_id" of relation "frontier_entries" contains null values/, err.message,
                   "a rollback cannot invent the claim the data never had — it fails LOUDLY")
    end
  end
end

Minitest.after_run { puts "QUESTION_SCHEMA_OK" }

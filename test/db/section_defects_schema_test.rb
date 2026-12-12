# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../support/proposal_fixtures"

# THE SECTION DEFECTS TABLE (I64 `section-review`, ENTRY 2 arc 4, AC1). One
# migration (`20261216090000_section_defects.rb` — the spec seat's reference,
# landed byte-for-byte) creates `section_defects`, ADDS
# `uq_section_drafts_id_quest` (the composite FK's target, BEFORE the table
# that references it), DROPS `ck_section_drafts_unaccepted`, and WIDENED
# the retired exit-label CHECK by the seven loop labels (D18) —
# the widening is RETIRED by I68 `router-cutover` (the table and its exit
# CHECK are gone; the label vocabulary is
# `Kquest::Routing::Vocabulary::EXIT_LABELS`, proven in this file's law test).
#
# The catalogue is read from `pg_constraint` / `information_schema` and every
# CHECK is exercised with a direct INSERT inside
# `conn.transaction(savepoint: true)` (the section_drafts_schema_test shape —
# a failed insert inside a plain transactional test POISONS the test's
# transaction). The honest `down` runs inside `rollback: :always`
# transactions: the database stays migrated.
class SectionDefectsSchemaTest < Minitest::Test
  MIGRATION = "20261216090000_section_defects.rb".freeze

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
    @draft_id = conn[:section_drafts].insert(
      user_id: @user_id, quest_id: @quest_id, section_question_id: @question_id,
      deliverable: "the prose that binds[^1]", revision: 2
    )
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  # ── the catalogue ───────────────────────────────────────────────────────

  def constraint_def(name)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ?",
               name).first&.fetch(:def)
  end

  def constraint_type(name)
    conn.fetch("SELECT contype FROM pg_constraint WHERE conname = ?", name).first&.fetch(:contype)
  end

  def fk_delete_action(name)
    conn.fetch("SELECT confdeltype FROM pg_constraint WHERE conname = ?", name).first&.fetch(:confdeltype)
  end

  def insert_defect(overrides = {})
    conn[:section_defects].insert(
      {user_id: @user_id, quest_id: @quest_id, section_draft_id: @draft_id,
       draft_revision: 1, kind: "prose", text: "tighten the paragraph",
       raised_by_phase_id: @phase_id, raised_by: "model"}.merge(overrides)
    )
  end

  def defect_count
    conn[:section_defects].where(quest_id: @quest_id).count
  end

  # ── AC1. the table, its CHECKs, its three cascades ─────────────────────

  def test_the_catalogue_carries_the_table_its_checks_and_three_cascades
    columns = conn.fetch(
      "SELECT column_name, data_type, is_nullable FROM information_schema.columns " \
      "WHERE table_schema = 'public' AND table_name = 'section_defects' ORDER BY ordinal_position"
    ).to_a.each_with_object({}) { |r, h| h[r[:column_name]] = r }
    {
      "id" => "uuid", "user_id" => "uuid", "quest_id" => "uuid",
      "section_draft_id" => "uuid", "draft_revision" => "integer", "kind" => "text",
      "text" => "text", "raised_by_phase_id" => "uuid", "raised_by" => "text",
      "resolved_at" => "timestamp with time zone", "resolution" => "text",
      "created_at" => "timestamp with time zone"
    }.each do |name, type|
      assert_equal type, columns.fetch(name)&.fetch(:data_type),
                   "section_defects.#{name} is #{type} (read from the catalogue)"
    end
    # the six CHECKs by name
    %w[ck_section_defects_kind ck_section_defects_text ck_section_defects_raised_by
       ck_section_defects_machine_kinds ck_section_defects_revision
       ck_section_defects_resolution].each do |name|
      assert_equal "c", constraint_type(name), "#{name} is a CHECK"
    end
    assert_match(/kind = ANY/, constraint_def("ck_section_defects_kind"))
    assert_match(/raised_by = 'machine'::text\) OR \(kind <> ALL/,
                 constraint_def("ck_section_defects_machine_kinds"),
                 "the builder/judge law as schema: a model-raised row is never citation or warrant")
    # the composite FK target the defect FK needs (added BEFORE the table)
    assert_equal "u", constraint_type("uq_section_drafts_id_quest")
    assert_equal "UNIQUE (id, quest_id)", constraint_def("uq_section_drafts_id_quest")
    assert_nil constraint_type("ck_section_drafts_unaccepted"),
               "the no-accept CHECK is DROPPED — acceptance is this entry's"
    # the three quest-scoped CASCADE FKs
    {
      "fk_section_defects_draft" =>
        "FOREIGN KEY (section_draft_id, quest_id) REFERENCES section_drafts(id, quest_id) ON DELETE CASCADE",
      "fk_section_defects_quest" =>
        "FOREIGN KEY (quest_id, user_id) REFERENCES quests(id, user_id) ON DELETE CASCADE",
      "fk_section_defects_phase" =>
        "FOREIGN KEY (raised_by_phase_id, quest_id) REFERENCES phases(id, quest_id) ON DELETE CASCADE"
    }.each do |name, defn|
      assert_equal defn, constraint_def(name), "#{name} is the house composite shape"
      assert_equal "c", fk_delete_action(name), "#{name} deletes by CASCADE"
    end
    # the partial open-list index
    index = conn.fetch("SELECT indexdef FROM pg_indexes WHERE indexname = ?",
                       "idx_section_defects_draft_open").first
    refute_nil index, "the partial open-list index exists"
    assert_match(/WHERE.*resolved_at IS NULL/, index[:indexdef])
  end

  def test_every_check_refuses_its_violation
    # kind over the six only
    assert_raises(Sequel::CheckConstraintViolation, "kind \"tone\" refused") do
      conn.transaction(savepoint: true) { insert_defect(kind: "tone") }
    end
    # non-blank text
    assert_raises(Sequel::CheckConstraintViolation, "blank text refused") do
      conn.transaction(savepoint: true) { insert_defect(text: "   ") }
    end
    # raised_by over {machine, model}
    assert_raises(Sequel::CheckConstraintViolation, "raised_by \"operator\" refused") do
      conn.transaction(savepoint: true) { insert_defect(raised_by: "operator") }
    end
    # THE BUILDER/JUDGE LAW: a MODEL row is never citation or warrant
    assert_raises(Sequel::CheckConstraintViolation, "a model citation row refused") do
      conn.transaction(savepoint: true) { insert_defect(raised_by: "model", kind: "citation") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a model warrant row refused") do
      conn.transaction(savepoint: true) { insert_defect(raised_by: "model", kind: "warrant") }
    end
    # …while a MACHINE row of each lands
    insert_defect(raised_by: "machine", kind: "citation", text: "a kb: hash is transcribed")
    insert_defect(raised_by: "machine", kind: "warrant", text: "an unwarranted assertion")
    # draft_revision >= 1
    assert_raises(Sequel::CheckConstraintViolation, "revision 0 refused") do
      conn.transaction(savepoint: true) { insert_defect(draft_revision: 0) }
    end
    # resolution pairs with resolved_at and is only 'superseded'
    assert_raises(Sequel::CheckConstraintViolation, "a resolution without resolved_at refused") do
      conn.transaction(savepoint: true) { insert_defect(resolution: "superseded") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a resolved_at without resolution refused") do
      conn.transaction(savepoint: true) { insert_defect(resolved_at: Time.now) }
    end
    assert_raises(Sequel::CheckConstraintViolation, "resolution \"revised\" refused") do
      conn.transaction(savepoint: true) { insert_defect(resolved_at: Time.now, resolution: "revised") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "resolution \"accepted\" refused") do
      conn.transaction(savepoint: true) { insert_defect(resolved_at: Time.now, resolution: "accepted") }
    end
    # the legal supersession stands
    insert_defect(resolved_at: Time.now, resolution: "superseded")
    assert_equal 3, defect_count, "the three legal rows stand; every refused insert created nothing"
  end

  def test_accepted_at_is_writable_now
    conn[:section_drafts].where(id: @draft_id).update(accepted_at: Sequel.lit("now()"))
    row = conn[:section_drafts].where(id: @draft_id).first
    refute_nil row[:accepted_at], "accepted_at is writable — the drop is live"
  end

  def test_the_cascades_carry_the_defects
    insert_defect(raised_by: "machine", kind: "citation", text: "a kb: hash is transcribed")
    insert_defect
    assert_equal 2, defect_count

    conn.transaction do
      # the draft row delete: fk_section_defects_draft's cascade
      conn[:section_drafts].where(id: @draft_id).delete
      assert_equal 0, defect_count, "the draft's delete cascaded its defects"
      raise Sequel::Rollback
    end
    assert_equal 2, defect_count, "the rollback restores the rows"

    # the raising phase delete: fk_section_defects_phase's cascade — a
    # STANDALONE phase (nothing spawns from it; the setup phase is the
    # question's spawned_by and cannot go first) raises a row that dies with
    # it while the draft row stands.
    verdict_phase = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id,
                                         kind: "verification")
    insert_defect(kind: "rival", text: "the rival stands unaddressed",
                  raised_by_phase_id: verdict_phase)
    assert_equal 3, defect_count
    conn[:phases].where(id: verdict_phase).delete
    assert_equal 2, defect_count, "the phase's delete cascaded the rows it raised"

    conn.transaction do
      # the quest delete: fk_section_defects_quest's cascade (a minimal quest
      # whose only dependents are its own rows)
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
      draft = conn[:section_drafts].insert(
        user_id: @user_id, quest_id: quest, section_question_id: question,
        deliverable: "the prose", revision: 1
      )
      conn[:section_defects].insert(
        user_id: @user_id, quest_id: quest, section_draft_id: draft, draft_revision: 1,
        kind: "intent", text: "the intent drifts", raised_by_phase_id: phase, raised_by: "model"
      )
      conn[:frontier_entries].where(id: question).delete
      conn[:phases].where(id: phase).delete
      conn[:chapters].where(quest_id: quest).delete
      conn[:quests].where(id: quest).delete
      assert_equal 0, conn[:section_defects].where(quest_id: quest).count,
                   "the quest's delete removed its defects by construction"
      raise Sequel::Rollback
    end
    assert_equal 2, defect_count
  end

  # ── the honest down ─────────────────────────────────────────────────────

  def test_the_down_refuses_while_rows_exist_and_restores_with_none
    require_relative "../../config/db/migrate/#{MIGRATION.delete_suffix('.rb')}"

    # (1) a defect row refuses the table drop
    insert_defect
    conn.transaction(rollback: :always) do
      err = assert_raises(Sequel::DatabaseError,
                          "the down refuses loudly while a defect row exists") do
        conn.run KquestSectionDefects::DDL_DOWN_REFUSAL
      end
      assert_includes err.message, "SECTION-DEFECTS-DOWN-REFUSED"
    end
    assert_equal 1, defect_count, "the refusal dropped nothing and created nothing"

    # (2) an accepted draft refuses too
    conn[:section_defects].delete
    conn[:section_drafts].where(id: @draft_id).update(accepted_at: Sequel.lit("now()"))
    conn.transaction(rollback: :always) do
      err = assert_raises(Sequel::DatabaseError,
                          "the down refuses loudly while an accepted draft exists") do
        conn.run KquestSectionDefects::DDL_DOWN_REFUSAL
      end
      assert_includes err.message, "SECTION-DEFECTS-DOWN-REFUSED"
    end
    conn[:section_drafts].where(id: @draft_id).update(accepted_at: nil)

    # (3) with neither, the down runs and restores every change exactly — all
    # inside a rolled-back transaction; the database stays migrated (the I61
    # down proof's shape, one entry deeper). The I66/I65/I64 exit-CHECK unwind
    # is GONE (I68 `router-cutover`: the retired transition table and its
    # exit CHECK are retired — there is nothing left to unwind but this
    # migration's own two DDL changes).
    conn.transaction(rollback: :always) do
      conn.run KquestSectionDefects::DDL_DOWN_REFUSAL
      conn.run KquestSectionDefects::DDL_DOWN
      assert_nil conn.fetch("SELECT to_regclass('public.section_defects') AS t").first[:t],
                 "the table is gone"
      refute_nil constraint_type("ck_section_drafts_unaccepted"),
                 "the no-accept CHECK is restored"
      assert_equal "CHECK ((accepted_at IS NULL))", constraint_def("ck_section_drafts_unaccepted")
      assert_nil constraint_type("uq_section_drafts_id_quest"),
                 "the composite FK target is restored away"
      # the replay restores the migrated shape byte-for-byte
      conn.run KquestSectionDefects::DDL_UP
      assert_equal "u", constraint_type("uq_section_drafts_id_quest")
    end
    assert_equal 0, defect_count
    refute_nil conn.fetch("SELECT to_regclass('public.section_defects') AS t").first[:t],
               "the live database stays migrated — the rollback restored the replay"
  end

  # The D18 exit-CHECK widening is RETIRED by I68 — the loop labels' law is
  # CODE: `Vocabulary::EXIT_LABELS` keeps every label the retired CHECK
  # admitted (45), and each of the migration's own seven loop labels is in
  # the vocabulary AND still some `Kquest::Routing::RULES` exit — the loop
  # law is code, never a CHECK's bytes.
  def test_the_loop_exit_labels_are_the_vocabulary_s_law
    require_relative "../../config/db/migrate/#{MIGRATION.delete_suffix('.rb')}"
    assert_equal(45, Kquest::Routing::Vocabulary::EXIT_LABELS.size,
                 "the vocabulary keeps every label the retired CHECK admitted")
    assert_equal(KquestSectionDefects::BASE_EXIT_LABELS,
                 Kquest::Routing::Vocabulary::EXIT_LABELS.first(30),
                 "the I56-widened base's 30 keep their landed order (the migration's own list)")
    assert_equal(7, KquestSectionDefects::LOOP_EXIT_LABELS.size,
                 "the migration's own seven")
    assert_equal(KquestSectionDefects::LOOP_EXIT_LABELS,
                 Kquest::Routing::Vocabulary::EXIT_LABELS[30, 7],
                 "the seven labels keep their landed CHECK place (the I64 widening, as code)")
    KquestSectionDefects::LOOP_EXIT_LABELS.each do |label|
      assert_includes(Kquest::Routing::Vocabulary::EXIT_LABELS, label,
                      "#{label} is in the vocabulary")
      carriers = Kquest::Routing::RULES.select { |r| r.exit == label }
      assert_equal(1, carriers.size, "#{label}: exactly one live rule carries it")
      rule = carriers.first
      assert_equal("phase_complete", rule.event, "#{label}: the loop rides the boundary event")
      assert_includes(Kquest::Routing::Vocabulary::FROM_PHASES, rule.from,
                      "#{label}: the carrier's from leg is vocabulary")
      assert_includes(Kquest::Routing::Vocabulary::TARGETS, rule.to,
                      "#{label}: the carrier's target is vocabulary")
    end
    assert_equal(42, Kquest::Routing::ExitLabels::ALL.size,
                 "42 of the 45 labels are live rule exits — the vocabulary is the superset")
    assert_empty(Kquest::Routing::RULES.map(&:exit).uniq - Kquest::Routing::Vocabulary::EXIT_LABELS,
                 "no rule carries a label outside the vocabulary — the closure the CHECK enforced")
  end
end

Minitest.after_run { puts "SECTION_DEFECTS_SCHEMA_OK" }

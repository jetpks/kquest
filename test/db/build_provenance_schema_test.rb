# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"

# I25 `build-provenance` (I01 DR-30 — ruling B′): the migration
# 20261205010000_add_build_provenance's two objects under test —
# `claims.built_for_chapter_id` (β) and `chapter_builds` (γ). The house laws:
# quest-scoped composite FKs make a cross-quest reference unrepresentable;
# NULL is legal (a claim minted outside any question); one declaration per
# chapter per PHASE; a blank note is no note; the down restores the prior
# shape (run in a transaction, rolled back — the I21 precedent).
class BuildProvenanceSchemaTest < Minitest::Test
  include ToolRig

  MIGRATION = "config/db/migrate/20261205010000_add_build_provenance.rb"

  def setup
    mint
  end

  def chapter(quest_id: @quest_id, position: 1, title: "ch")
    conn[:chapters].insert(user_id: @user_id, quest_id: quest_id, position: position,
                           title: title, state: "active", source: "test")
    conn[:chapters].where(quest_id: quest_id, position: position).first[:id]
  end

  def builds = conn[:chapter_builds].where(quest_id: @quest_id)

  def claim(seq:, quest_id: @quest_id)
    PipelineFixtures.mint_claim(conn, user_id: @user_id, quest_id: quest_id, seq: seq,
                                text: "provenance probe #{seq}")
  end

  def second_quest
    @second_quest ||= conn[:quests].insert(handle: IdentityFixtures.handle(:quest), user_id: @user_id, topic: "another quest",
                                            web_call_budget: 16, token_budget: 1_000_000,
                                            spend_budget_usd: 1.0)
  end

  def build(chapter_id:, phase_id: @session[:phase_id], note: "worked it")
    conn[:chapter_builds].insert(user_id: @user_id, quest_id: @quest_id, chapter_id: chapter_id,
                                 phase_id: phase_id, note: note)
  end

  def migration_sql(block)
    text = File.read(File.expand_path("../../#{MIGRATION}", __dir__))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  # ── β: claims.built_for_chapter_id ─────────────────────────────────────

  def test_null_is_legal_the_landed_shape
    id = claim(seq: 1)
    assert_nil conn[:claims].where(id: id).first[:built_for_chapter_id]
  end

  def test_a_built_for_claim_names_a_chapter_and_its_index_answers
    ch = chapter
    id = claim(seq: 1)
    conn[:claims].where(id: id).update(built_for_chapter_id: ch)
    assert_equal ch, conn[:claims].where(id: id).first[:built_for_chapter_id]
    indexdef = conn.fetch("SELECT indexdef FROM pg_indexes WHERE tablename = 'claims' AND indexname = 'idx_claims_built_for_chapter'").single_value
    assert_match(/ON public\.claims USING btree \(built_for_chapter_id\) WHERE \(built_for_chapter_id IS NOT NULL\)/, indexdef,
                 "the FK's lookups ride the partial index")
  end

  def test_the_fk_rejects_a_chapter_of_another_quest
    chapter(position: 1)
    foreign = chapter(quest_id: second_quest, position: 1)
    id = claim(seq: 1)
    assert_raises(Sequel::ForeignKeyConstraintViolation) do
      conn.transaction do
        conn[:claims].where(id: id).update(built_for_chapter_id: foreign)
      end
    end
  end

  def test_the_fk_rejects_an_unknown_chapter
    id = claim(seq: 1)
    assert_raises(Sequel::ForeignKeyConstraintViolation) do
      conn.transaction do
        conn[:claims].where(id: id).update(built_for_chapter_id: "00000000-0000-4000-8000-000000000001")
      end
    end
  end

  # ── γ: chapter_builds ──────────────────────────────────────────────────

  def test_a_declaration_row_carries_its_shape
    ch = chapter(title: "the question")
    build(chapter_id: ch, note: "worked question 1: one claim minted")
    row = builds.first
    assert_equal @quest_id, row[:quest_id]
    assert_equal ch, row[:chapter_id]
    assert_equal @session[:phase_id], row[:phase_id]
    assert_equal "worked question 1: one claim minted", row[:note]
    assert_match(/\A[0-9a-f-]{36}\z/, row[:id])
  end

  def test_one_declaration_per_chapter_per_phase
    ch = chapter
    build(chapter_id: ch, note: "first")
    assert_raises(Sequel::UniqueConstraintViolation) { conn.transaction { build(chapter_id: ch, note: "second") } }
    other_phase = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose",
                                       round_no: 2, attempt_no: 1, state: "pending")
    build(chapter_id: ch, phase_id: other_phase, note: "the next round declares again")
    assert_equal 2, builds.where(chapter_id: ch).count, "the history is per round"
  end

  def test_a_blank_note_is_no_note
    ch = chapter
    assert_raises(Sequel::CheckConstraintViolation) { conn.transaction { build(chapter_id: ch, note: "   ") } }
  end

  def test_the_chapter_fk_is_quest_scoped
    foreign = chapter(quest_id: second_quest, position: 1)
    assert_raises(Sequel::ForeignKeyConstraintViolation) { conn.transaction { build(chapter_id: foreign) } }
  end

  def test_the_phase_fk_is_quest_scoped
    ch = chapter
    foreign_phase = conn[:phases].insert(user_id: @user_id, quest_id: second_quest, kind: "decompose",
                                         round_no: 1, attempt_no: 1, state: "pending")
    assert_raises(Sequel::ForeignKeyConstraintViolation) { conn.transaction { build(chapter_id: ch, phase_id: foreign_phase) } }
  end

  def test_the_down_restores_the_prior_shape_and_the_up_reapplies
    ch = chapter
    build(chapter_id: ch)
    conn.transaction do
      conn.run(migration_sql(:down))
      refute conn.table_exists?(:chapter_builds), "chapter_builds is gone"
      refute_includes conn.schema(:claims, reload: true).map { |c| c[0] }, :built_for_chapter_id, "the column is gone"
      conn.run(migration_sql(:up))
      assert conn.table_exists?(:chapter_builds), "the up reapplies cleanly"
      assert_includes conn.schema(:claims, reload: true).map { |c| c[0] }, :built_for_chapter_id
      raise Sequel::Rollback
    end
    assert_equal 1, builds.count, "rolled back — the declaration survives"
  end

  # I30 (I01 DR-32) added the remediate kind's migration after this one — the
  # I25 migration is present and followed by later law (a floor, never a pin
  # on whatever migration is newest).
  def test_the_migration_is_recorded_and_followed_only_by_later_law
    names = Dir[File.expand_path("../../config/db/migrate/*.rb", __dir__)].sort
    assert_includes names.map { |n| File.basename(n) }, "20261205010000_add_build_provenance.rb"
    assert_operator names.size, :>=, 33
  end
end

# frozen_string_literal: true

require_relative "../support/tool_rig"
require_relative "../support/identity_fixtures"

# EVERY QUEST HAS EXACTLY ONE HANDLE, AND ITS UUID PK IS UNTOUCHED (I52
# `report-identity`; §AC6, §G4 D1).
#
# The blob layout needs a printable PARENT name (`reports/quest-<b58>/…`), so
# `quests` gains `handle text COLLATE "C" NOT NULL` with a CHECK and a
# case-insensitive unique index — minted in RUBY at every insert, never by a
# trigger or a column default (§G4 D1: base58 has no SQL encoder, and a plpgsql
# mint would be a second implementation of the alphabet).
#
# THE RULING MOST LIKELY TO DRIFT BY ACCIDENT IS THE ONE THIS FILE GUARDS
# HARDEST: `quests.id` stays `uuid`, stays the primary key, and stays the target
# of the SAME set of composite foreign keys it was at the base. "While we are
# here, the uuid could become the handle too" would re-key 24 constraints and
# §AC6 is the wall.
class QuestHandleTest < Minitest::Test
  include ToolRig

  BASE = "47e4ba8".freeze

  def setup
    mint
  end

  def repo_root = File.expand_path("../..", __dir__)

  # ── the catalog ─────────────────────────────────────────────────────────

  def test_the_handle_is_text_in_the_c_collation_and_not_null
    assert_equal "text", column("quests", "handle")[:data_type]
    assert_equal "NO", column("quests", "handle")[:is_nullable]
    assert_equal "C", conn.fetch("SELECT c.collname AS c FROM pg_attribute a " \
                                 "JOIN pg_collation c ON c.oid = a.attcollation " \
                                 "WHERE a.attrelid = 'quests'::regclass AND a.attname = 'handle'").first[:c]
  end

  def test_the_handle_check_is_the_quest_grammar
    assert_equal "CHECK ((handle ~ '^quest-[1-9A-HJ-NP-Za-km-z]{10}$'::text))",
                 constraint_def("ck_quests_handle")
  end

  def test_the_case_law_index_exists_by_name
    assert_equal "CREATE UNIQUE INDEX uq_quests_handle_lower ON public.quests " \
                 "USING btree (lower(handle))",
                 conn.fetch("SELECT indexdef FROM pg_indexes WHERE indexname = ?",
                            "uq_quests_handle_lower").first&.fetch(:indexdef)
  end

  def test_the_uuid_pk_is_not_re_keyed
    assert_equal "uuid", conn.fetch("SELECT format_type(atttypid, NULL) AS t FROM pg_attribute " \
                                    "WHERE attrelid = 'quests'::regclass AND attname = 'id'").first[:t]
    assert_equal "PRIMARY KEY (id)", constraint_def("quests_pkey")
    assert_match(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/,
                 conn[:quests].where(id: @quest_id).get(:id),
                 "the row's own PK is still a uuid, beside its handle")
  end

  # The set, not the count: a lane that dropped one composite FK and added
  # another would pass a count and fail this (the base's set is read out of the
  # base's own dump, never transcribed here).
  #
  # I55 `frozen-artifact` adds ONE quest-scoped relation, and its FK is the house's
  # composite shape on purpose (`report_baselines` FKs on `(quest_id, user_id)`, so a
  # baseline cannot point at another tenant's quest — the `fk_report_versions_quest`
  # precedent). The base's set is therefore compared with exactly that one entry
  # ADDED, and nothing else: a DROPPED FK still fails, and any second unlisted
  # reference still fails.
  ADDED_BY_I55 = [["fk_report_baselines_quest",
                   "FOREIGN KEY (quest_id, user_id) REFERENCES quests(id, user_id)"]].freeze

  # I60 `first-try-tools` adds the search-results ledger with an ON DELETE
  # CASCADE single-column FK (the briefing_turns / cap_records precedent):
  # a quest delete removes its ledger rows by construction — none of the 19
  # quest-deleting fixture teardowns needs an edit (§S5).
  ADDED_BY_I60 = [["search_results_quest_id_fkey",
                   "FOREIGN KEY (quest_id) REFERENCES quests(id) ON DELETE CASCADE"]].freeze

  # I61 `section-drafts` adds the table's tenant FK in the composite house
  # shape WITH the cascade (R7 — the report_baselines shape plus the ledger's
  # delete rule): a quest delete removes its drafts by construction, so none
  # of the 18 quest-deleting fixture teardowns needs an edit (§G5's census).
  ADDED_BY_I61 = [["fk_section_drafts_quest",
                   "FOREIGN KEY (quest_id, user_id) REFERENCES quests(id, user_id) " \
                   "ON DELETE CASCADE"]].freeze
  # I64 section-review re-aim (the synthetic tip's whole-suite hunt): the
  # defects table's quest FK joins the set.
  ADDED_BY_I64 = [["fk_section_defects_quest",
                   "FOREIGN KEY (quest_id, user_id) REFERENCES quests(id, user_id) " \
                   "ON DELETE CASCADE"]].freeze

  def test_the_foreign_keys_referencing_quests_are_the_bases_set
    assert_equal (base_quest_fk_set + ADDED_BY_I55 + ADDED_BY_I60 + ADDED_BY_I61 + ADDED_BY_I64).sort,
                 live_quest_fk_set,
                 "the set of foreign keys referencing quests is #{BASE}'s set plus exactly the " \
                 "promise's, the ledger's, the drafts' and the defects' — every other FK is " \
                 "unlisted-but-still-compared"
  end

  # ── the refusals ────────────────────────────────────────────────────────

  def test_a_quest_without_a_handle_is_refused
    error = assert_raises(Sequel::NotNullConstraintViolation) do
      conn.transaction { plain_quest }
    end
    assert_match(/null value in column "handle" of relation "quests"/, error.message)
  end

  def test_a_malformed_handle_is_refused
    ["quest-2NEpo7sxT", "quest-2NEpo7sxT0", "quest-2NEpo7sxlq", "report-2NEpo7sxTq",
     " quest-2NEpo7sxTq", "quest-2NEpo7sxTq "].each do |bad|
      assert_raises(Sequel::CheckConstraintViolation, "#{bad.inspect} must be refused") do
        conn.transaction { plain_quest(handle: bad) }
      end
    end
  end

  def test_two_case_twin_handles_are_one_path_and_are_refused
    # §2.9's measured class: APFS + Shrine's FileSystem are case-insensitive, so
    # two case-different handles are ONE object path. The functional index turns
    # the silent overwrite into a mint-time refusal.
    plain_quest(handle: "quest-AAAAAAAAAA")
    error = assert_raises(Sequel::UniqueConstraintViolation) do
      conn.transaction { plain_quest(handle: "quest-aaaaaaaaaa") }
    end
    assert_match(/uq_quests_handle_lower/, error.message)
    assert_equal 1, conn[:quests].where(Sequel.lit("lower(handle) = ?", "quest-aaaaaaaaaa")).count
  end

  def test_a_minted_handle_is_what_the_column_admits
    handle = IdentityFixtures.handle(:quest)
    id = plain_quest(handle: handle)
    assert_equal handle, conn[:quests].where(id: id).get(:handle)
    assert_equal handle, conn[:quests].where(handle: handle).get(:handle),
                 "an exact lookup finds it"
    assert_equal handle, conn[:quests].where(Sequel.lit("lower(handle) = lower(?)", handle.swapcase)).get(:handle),
                 "and a pasted, case-swapped handle resolves through lower()"
  end

  private

  # A quest row with no fixture sugar — the raw insert the refusals need.
  def plain_quest(handle: :omitted)
    row = {user_id: @user_id, topic: "quest handle probe", web_call_budget: 0,
           token_budget: 0, spend_budget_usd: 0}
    row[:handle] = handle unless handle == :omitted
    conn[:quests].insert(row)
  end

  def column(table, name)
    conn.fetch("SELECT is_nullable, data_type FROM information_schema.columns " \
               "WHERE table_name = ? AND column_name = ?", table, name).first
  end

  def constraint_def(name)
    conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint WHERE conname = ?",
               name).first&.fetch(:def)
  end

  def live_quest_fk_set
    conn.fetch("SELECT conname, pg_get_constraintdef(oid) AS def FROM pg_constraint " \
               "WHERE confrelid = 'quests'::regclass AND contype = 'f' ORDER BY conname")
        .map { |row| [row[:conname], row[:def]] }
  end

  # The base's own dump is the byte source (the `proposal_schema_test` pattern):
  # a transcription here could agree with a drifted database.
  def base_quest_fk_set
    text = `git -C #{repo_root} show #{BASE}:config/db/structure.sql`
    raise "git show #{BASE}:config/db/structure.sql failed" unless $?.success?

    text.scan(/ADD CONSTRAINT (\S+) (FOREIGN KEY \(.*?\) REFERENCES public\.quests\([^)]*\)[^;]*);/)
        .map { |name, body| [name, body.gsub("public.", "")] }
        .sort
  end
end

Minitest.after_run { puts "QUEST_HANDLE_OK" }

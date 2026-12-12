# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"
require_relative "../../lib/kquest/engine/session_supervisor"

# THE SESSION'S DOOR-PURPOSE DDL (I51 `briefing-pen`; AC1). One migration
# (`20261210090000_session_purpose.rb`) gives a session row the fact of WHY it
# was opened — `purpose` over the closed four-value vocabulary — plus the
# driver pairing that makes the old status-keyed inference unrepresentable, and
# the briefing's terminus (`finalized_at`) with the law that only a briefing
# row that has ENDED can carry it.
#
# THE LAW THIS FILE KEEPS: every CHECK is read from the CATALOG
# (`pg_constraint` / `information_schema`) and exercised with a direct INSERT or
# UPDATE — never read back out of the migration's own text, which a migration
# could always agree with itself about. `ck_quests_state` is asserted UNCHANGED
# (five values, no `briefing`): the terminus is a session fact, never a quest
# state. And the `down` is proved BOTH WAYS inside a rolled-back transaction:
# it must REFUSE LOUDLY while a briefing is finalized (a rollback cannot
# un-accept a skeleton) and it must restore the base's `sessions` shape when none
# is. The `up`'s backfill is proved the same way: it REFUSES while an operator
# session is open (a pre-E2 row cannot say which door opened it) and names every
# closed historical operator row `briefing` when none is.
class SessionPurposeSchemaTest < Minitest::Test
  MIGRATION = "20261210090000_session_purpose.rb".freeze
  CHECKS = %w[ck_sessions_purpose ck_sessions_purpose_driver ck_sessions_finalized].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
    @phase_id = conn[:phases].insert(user_id: @user_id, quest_id: @quest_id, kind: "decompose")
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def repo_root = File.expand_path("../..", __dir__)

  # The migration's own SQL, executed (never asserted against) — the down and
  # the backfill arms need the bytes.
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
    conn.fetch("SELECT is_nullable, column_default FROM information_schema.columns " \
               "WHERE table_name = ? AND column_name = ?", table, name).first
  end

  # A raw failing statement MUST ride a savepoint (test_isolation.rb: the
  # suite's transactional default would otherwise be poisoned by the abort).
  def rejected(klass)
    assert_raises(klass) { conn.transaction { yield } }
  end

  # A session row with every column supplied, so each arm states only what it
  # is about. `purpose` is absent on purpose: the DEFAULT and the pairing CHECK
  # are the subject.
  def session(driver:, purpose: :none, ended: false, quest_id: @quest_id, phase_id: @phase_id)
    row = {user_id: @user_id, quest_id: quest_id, phase_id: phase_id,
           mode: driver == "operator" ? "interactive" : "autonomous",
           driver: driver, model: "schema-test-model",
           started_at: Sequel.lit("now()"),
           ended_at: ended ? Sequel.lit("now()") : nil}
    row[:purpose] = purpose unless purpose == :none
    conn[:sessions].insert(row)
  end

  # ── the live shape ─────────────────────────────────────────────────────

  def test_purpose_is_not_null_defaults_to_phase_and_carries_the_four_value_vocabulary
    info = column("sessions", "purpose")
    refute_nil info, "sessions.purpose exists"
    assert_equal "NO", info[:is_nullable], "a session always says what it is"
    assert_includes info[:column_default].to_s, "'phase'", "the orchestrator side's honest default"

    defn = constraint_def("ck_sessions_purpose").to_s
    %w[phase briefing repair operator_write].each do |value|
      assert_includes defn, "'#{value}'", "the vocabulary names #{value}"
    end
    assert_equal 4, defn.scan(/'([a-z_]+)'::text/).flatten.size,
                 "and exactly four values — a fifth would be a second truth"
  end

  def test_the_driver_pairing_is_the_law_both_ways
    defn = constraint_def("ck_sessions_purpose_driver").to_s
    assert_includes defn, "orchestrator", "the pairing constraint is on the live database"
    assert_includes defn, "operator", "both sides are named"

    # orchestrator ⇒ phase: a briefing on the autonomous loop is unrepresentable.
    rejected(Sequel::CheckConstraintViolation) { session(driver: "orchestrator", purpose: "briefing") }

    # operator ⇒ briefing|repair|operator_write: `phase` on an operator row is
    # exactly the shape the old status inference produced, so it cannot exist.
    err = rejected(Sequel::CheckConstraintViolation) { session(driver: "operator", purpose: "phase") }
    assert_match(/ck_sessions_purpose_driver/, err.message)

    # The default does NOT rescue an operator insert — that is the point.
    err = rejected(Sequel::CheckConstraintViolation) { session(driver: "operator") }
    assert_match(/ck_sessions_purpose_driver/, err.message)
  end

  def test_the_legal_pairs_land
    assert session(driver: "orchestrator") # default phase
    assert session(driver: "operator", purpose: "briefing")
    assert session(driver: "operator", purpose: "repair")
    assert session(driver: "operator", purpose: "operator_write")
    assert_equal 4, conn[:sessions].where(quest_id: @quest_id).count
  end

  def test_finalized_at_cannot_stand_on_a_repair_row
    id = session(driver: "operator", purpose: "repair", ended: true)

    err = rejected(Sequel::CheckConstraintViolation) do
      conn[:sessions].where(id: id).update(finalized_at: Sequel.lit("now()"))
    end
    assert_match(/ck_sessions_finalized/, err.message,
                 "a repair session stewards the graph — it cannot accept a skeleton")
  end

  def test_finalized_at_requires_an_ended_session
    id = session(driver: "operator", purpose: "briefing")

    rejected(Sequel::CheckConstraintViolation) do
      conn[:sessions].where(id: id).update(finalized_at: Sequel.lit("now()"))
    end

    conn[:sessions].where(id: id).update(ended_at: Sequel.lit("now()"))
    conn[:sessions].where(id: id).update(finalized_at: Sequel.lit("now()"))
    refute_nil conn[:sessions].where(id: id).get(:finalized_at),
               "a finalize both ENDS and ACCEPTS — the ended row carries it"
  end

  def test_finalized_at_cannot_exceed_ended_at
    id = session(driver: "operator", purpose: "briefing", ended: true)

    rejected(Sequel::CheckConstraintViolation) do
      conn[:sessions].where(id: id).update(finalized_at: Sequel.lit("now() + interval '1 hour'"))
    end
    conn[:sessions].where(id: id).update(finalized_at: Sequel.lit("now()"))
    assert conn[:sessions].where(id: id).get(:finalized_at)
  end

  def test_ck_quests_state_is_unchanged_five_values_and_no_briefing
    defn = constraint_def("ck_quests_state").to_s
    %w[active paused complete stopped archived].each do |state|
      assert_includes defn, "'#{state}'", "quests.state keeps #{state}"
    end
    refute_includes defn, "'briefing'", "the terminus is a SESSION fact — quests.state never moves"
    assert_equal 5, defn.scan(/'([a-z]+)'::text/).flatten.size, "five and only five"
  end

  # ── the insert site's law (the column's contract at its one writer) ────

  def test_launch_requires_a_purpose_keyword
    sup = Kquest::Engine::SessionSupervisor.new(conn: conn)
    err = assert_raises(ArgumentError) do
      sup.launch(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                 mode: "autonomous", driver: "orchestrator", model: "schema-test-model")
    end
    assert_match(/purpose/, err.message, "the door that opens the session must name it")
    assert_empty conn[:sessions].where(quest_id: @quest_id).to_a, "nothing was written"
  end

  def test_launch_refuses_a_purpose_outside_the_four_with_a_teaching_error
    sup = Kquest::Engine::SessionSupervisor.new(conn: conn)
    err = assert_raises(Kquest::Engine::Error) do
      sup.launch(user_id: @user_id, quest_id: @quest_id, phase_id: @phase_id,
                 mode: "autonomous", driver: "orchestrator", model: "schema-test-model",
                 purpose: "conversation")
    end
    %w[phase briefing repair operator_write].each do |value|
      assert_includes err.message, value, "the refusal names the legal vocabulary (#{value})"
    end
  end

  # ── the census: every door NAMES its purpose (F-2's condition 3) ───────

  # The required keyword is only as good as its callers, and the callers span
  # five roots. This census is the instrument that made the lane's own scope
  # measurable: it found four `script/**` call sites the spec's grep missed
  # (fence extension F-5) and one production-reachable path
  # (`ladder.rb:108` requires `script/scripted_quest_run`).
  #
  # EXCLUSIONS, each with its reason (an unexplained exclusion is how a census
  # rots):
  #   1. COMMENTS — prose about a door is not a call site;
  #   2. METHOD DEFINITIONS — `def launch(` / `def self.open_session!(` declare
  #      the keyword (asserted separately below), they do not pass it;
  #   3. TEST-LOCAL HELPERS — `launch(sup, driver:)` and friends in `test/` are
  #      the suite's own wrappers; they are checked at THEIR call to the real
  #      signature (which this same scan sees, because that call names
  #      `user_id:`), so excluding the wrapper's own argument list cannot hide a
  #      silent caller;
  #   5. THIS FILE — the deliberate OMISSION arm (`test_launch_requires_a_purpose_keyword`)
  #      is a silent call site BY DESIGN; it is the proof the keyword is required.
  #   4. `Queries::OperatorCompletion.open_session!` — a DIFFERENT method with a
  #      different signature (`(conn:, quest:)`) that supplies `purpose:`
  #      internally (`operator_write`, a one-off steering write); it is not
  #      `OperatorWrite.open_session!` and rewriting it would prompt a caller to
  #      name a purpose the loop already fixed.
  ROOTS = %w[lib slices app script test].freeze

  def repo_root = File.expand_path("../..", __dir__)

  # [path, expression] for every REAL call site of the two signatures.
  def purpose_call_sites
    sites = []
    ROOTS.each do |root|
      Dir[File.join(repo_root, root, "**", "*.rb")].sort.each do |path|
        text = File.read(path)
        text.scan(/(?:Kquest::Ui::OperatorWrite\.|OperatorCompletion\.|supervisor\.|@supervisor\.|sup\.|sup2\.|race_supervisor\.)?(open_session!|launch)\(/) do
          m = Regexp.last_match
          line_start = text.rindex("\n", m.begin(0)) || 0
          prefix = text[line_start...m.begin(0)]
          next if prefix.include?("#")                       # 1. a comment
          next if prefix.rstrip.end_with?("def", "def self.") # 2. a definition
          next if text[m.begin(0)...m.begin(0) + 60].start_with?("OperatorCompletion.open_session!") # 4.
          expr = balanced_call(text, text.index("(", m.begin(0)))
          next if expr.nil?
          # 5. THIS FILE — it carries the deliberate OMISSION arm (a launch with
          #    no `purpose:`, asserted to raise ArgumentError), so its own text is
          #    the one place a silent call site is the POINT.
          next if path.end_with?("test/db/session_purpose_schema_test.rb")
          # 3. a test-local wrapper (`launch(sup, driver:)`) does not carry the
          #    real signature's `user_id:` — its own call to the supervisor does,
          #    and this scan sees that one.
          next if m[1] == "launch" && !expr.include?("user_id:")
          sites << [path.delete_prefix("#{repo_root}/"), expr]
        end
      end
    end
    sites
  end

  def balanced_call(text, open_idx)
    depth = 0
    i = open_idx
    while i < text.length
      depth += 1 if text[i] == "("
      depth -= 1 if text[i] == ")"
      return text[open_idx..i] if depth.zero?

      i += 1
    end
    nil
  end

  def test_every_open_session_and_launch_call_site_names_its_purpose
    sites = purpose_call_sites
    silent = sites.reject { |_, expr| expr.include?("purpose:") }

    assert_empty silent.map { |path, expr| "#{path} :: #{expr.gsub(/\s+/, ' ')[0, 80]}" },
                 "a caller of a required-`purpose:` signature must NAME it — the keyword is the " \
                 "structural law (note §2.10, D2), and one silent caller re-opens the hole"
    assert_operator sites.size, :>=, 20,
                    "the scan's own soundness: the five roots carry the call sites (#{sites.size})"
  end

  def test_both_signatures_declare_purpose_as_a_required_keyword
    supervisor = File.read(File.join(repo_root, "lib", "kquest", "engine", "session_supervisor.rb"))
    operator = File.read(File.join(repo_root, "lib", "kquest", "ui", "operator_write.rb"))

    assert_match(/def launch\([^)]*purpose:\)/, supervisor,
                 "SessionSupervisor#launch requires it (a default would be the second truth D2 rejects)")
    refute_match(/def launch\([^)]*purpose: *[\w"']/, supervisor, "no default value")
    assert_match(/def open_session!\(conn, user:, quest:, purpose:\)/, operator,
                 "OperatorWrite.open_session! requires it too")
  end

  # ── the honest down, inside a rolled-back transaction ──────────────────

  def test_the_down_restores_the_base_sessions_shape
    conn.transaction(rollback: :always) do
      conn.run(migration_sql(:down))

      assert_nil column("sessions", "purpose"), "purpose is dropped"
      assert_nil column("sessions", "finalized_at"), "finalized_at is dropped"
      CHECKS.each { |name| assert_nil constraint_def(name), "#{name} is dropped" }
      %w[ck_sessions_driver ck_sessions_mode ck_sessions_model_nonempty ck_sessions_times
         ck_sessions_transcript_key].each do |name|
        refute_nil constraint_def(name), "#{name} is the base's own — untouched"
      end

      # The base shape accepts a raw operator insert without a purpose, which
      # is what "restored byte-for-byte" means here.
      session(driver: "operator", purpose: :none, ended: true)
    end
  end

  def test_the_down_refuses_loudly_while_a_briefing_is_finalized
    id = session(driver: "operator", purpose: "briefing", ended: true)
    conn[:sessions].where(id: id).update(finalized_at: Sequel.lit("now()"))

    conn.transaction(rollback: :always) do
      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:down)) }
      assert_match(/SESSION-PURPOSE-DOWN-REFUSED/, err.message,
                   "a rollback cannot un-accept a skeleton — it fails LOUDLY")
    end
  end

  # ── the backfill, both arms, inside rolled-back transactions ───────────

  def test_the_backfill_refuses_while_an_operator_session_is_open
    conn.transaction(rollback: :always) do
      conn.run(migration_sql(:down))
      session(driver: "operator", purpose: :none) # OPEN — the pre-E2 shape

      err = assert_raises(Sequel::DatabaseError) { conn.run(migration_sql(:up)) }
      assert_match(/SESSION-PURPOSE-BACKFILL-REFUSED/, err.message,
                   "guessing would re-serve a repair as a briefing — the migration will not")
      assert_match(/1 operator session/, err.message, "the count is named")
    end
  end

  def test_the_backfill_names_every_closed_operator_row_briefing_and_every_loop_row_phase
    conn.transaction(rollback: :always) do
      conn.run(migration_sql(:down))
      closed_operator = session(driver: "operator", purpose: :none, ended: true)
      loop_session = session(driver: "orchestrator", purpose: :none, ended: true)

      conn.run(migration_sql(:up))

      assert_equal "briefing", conn[:sessions].where(id: closed_operator).get(:purpose),
                   "the door was unrecorded: the value names the shape the row was SERVED as"
      assert_equal "phase", conn[:sessions].where(id: loop_session).get(:purpose),
                   "the loop's contract IS phase — that one is a fact, not a guess"
      refute_nil constraint_def("ck_sessions_purpose_driver"),
                 "and the pairing lands AFTER the backfill (an operator row would refuse it otherwise)"
    end
  end
end

Minitest.after_run { puts "SESSION_PURPOSE_OK" }

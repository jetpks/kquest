# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/orchestrator_fixtures"

# THE θ DDL (I47 `theta-replaces-mode`; BRIEF §6 L5/L6, §3, §4; AC2), RE-POINTED
# AT THE I68 CUTOVER. The ONE migration (`20261207120000_theta_replaces_mode.rb`)
# drops `quests.mode` and `ck_quests_mode`, adds θ / `stop` / their provenance on
# the quest and θ / its provenance on every chapter, and WIDENED the exit-label
# CHECK of the — now RETIRED — transition table: the table, its rows and
# its CHECKs are GONE, so the widening's proofs and the honest-down's
# transition-table arms leave with the table; the down is now asserted over the
# MIGRATION'S OWN SQL TEXT, and the widened vocabulary's law is
# `Kquest::Routing::Vocabulary` code (the closure the CHECKs enforced, pinned
# here over the 104 live rules). The θ/`stop` quest + chapter DDL is untouched
# by the cutover and stays exactly as I47 landed it. The
# settle_kind_schema_test chassis: OrchestratorFixtures tenancy, direct
# inserts, no ToolRig.
class ThetaSchemaTest < Minitest::Test
  MIGRATION = "20261207120000_theta_replaces_mode.rb"
  # The precedent that added the retired column + CHECK (history: never pruned,
  # and the source of the DDL the honest `down` must restore).
  PRECEDENT = "20261203080000_add_settle_phase_kind_and_quest_mode.rb"
  THETA_LABELS = %w[depth balanced breadth].freeze
  STOP_LABELS = %w[scope-complete churn].freeze
  SET_BY_LABELS = %w[model operator].freeze

  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    @tenancy = OrchestratorFixtures.mint_tenancy(conn)
    @user_id = @tenancy[:user_id]
    @quest_id = @tenancy[:quest_id]
  end

  def teardown
    OrchestratorFixtures.cleanup(conn, user_id: @user_id)
  end

  def repo_root = File.expand_path("../..", __dir__)

  def migration_sql(block, migration = MIGRATION)
    text = File.read(File.join(repo_root, "config", "db", "migrate", migration))
    part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
    part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
  end

  def base_migration(block, migration)
    `git -C #{repo_root} show 739b10f:config/db/migrate/#{migration}`
      .then do |text|
        part = block == :up ? text.split("up do").fetch(1).split("down do").first : text.split("down do").fetch(1)
        part.split("<<~'SQL'\n").fetch(1).split("\n    SQL\n").first
      end
  end

  def constraint_def(name, table)
    row = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                     "WHERE conname = ? AND conrelid = ?::regclass", name, table).first
    row && row[:def]
  end

  def labels(name, table)
    constraint_def(name, table)&.scan(/'([a-z0-9-]+)'::text/)&.flatten || []
  end

  def column(name, table)
    conn.fetch("SELECT column_name, data_type, is_nullable, column_default FROM information_schema.columns " \
               "WHERE table_name = ? AND column_name = ?", table, name).first
  end

  def chapter(position: 1, theta: nil, set_by: nil, reason: nil)
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: position,
                           title: "chapter #{position}", state: "active", source: "test",
                           theta: theta, theta_set_by: set_by, theta_reason: reason)
    conn[:chapters].where(quest_id: @quest_id, position: position).first
  end

  # ── the quest's four columns and their three CHECKs ───────────────────

  def test_the_quest_carries_theta_stop_and_their_provenance
    assert_equal "text", column("theta", "quests")[:data_type]
    assert_equal "NO", column("theta", "quests")[:is_nullable]
    assert_includes column("theta", "quests")[:column_default], "balanced"
    assert_includes column("stop", "quests")[:column_default], "scope-complete"
    assert_includes column("theta_set_by", "quests")[:column_default], "operator"
    assert_equal "YES", column("theta_reason", "quests")[:is_nullable]
    assert_nil column("mode", "quests"), "the retired column is gone from the live DDL"
  end

  def test_the_three_quest_checks_are_named_and_admit_exactly_their_values
    assert_equal THETA_LABELS, labels("ck_quests_theta", "quests")
    assert_equal STOP_LABELS, labels("ck_quests_stop", "quests")
    assert_equal SET_BY_LABELS, labels("ck_quests_theta_set_by", "quests")
    assert_nil constraint_def("ck_quests_mode", "quests"), "the retired CHECK is gone"
  end

  # ── the chapter's three nullable columns and the pair-consistency CHECK ─

  def test_the_chapter_carries_a_nullable_theta_with_its_provenance
    %w[theta theta_set_by theta_reason].each do |name|
      col = column(name, "chapters")
      refute_nil col, "#{name}: the column exists"
      assert_equal "YES", col[:is_nullable], "#{name}: nullable — an unset chapter inherits (a derivation)"
    end
    assert_equal THETA_LABELS, labels("ck_chapters_theta", "chapters")
    assert_equal SET_BY_LABELS, labels("ck_chapters_theta_set_by", "chapters")
    # the pair-consistency shape `ck_frontier_entries_chapter_provenance` uses,
    # plus BRIEF §6 L5's "every value carries who set it and why"
    defn = constraint_def("ck_chapters_theta_provenance", "chapters")
    assert_includes defn, "theta IS NULL", "all-or-nothing"
    assert_includes defn, "\\S", "the why must be non-blank with the value"
  end

  def test_an_unset_chapter_is_all_null_and_an_override_is_all_set
    row = chapter
    assert_nil [row[:theta], row[:theta_set_by], row[:theta_reason]].compact.first,
               "an unset chapter stores NOTHING — the quest's θ is a derivation, never a copy"

    ok = chapter(position: 2, theta: "breadth", set_by: "operator", reason: "read wide here")
    assert_equal %w[breadth operator], [ok[:theta], ok[:theta_set_by]]

    assert_raises(Sequel::CheckConstraintViolation, "a θ without a who") do
      conn.transaction { chapter(position: 3, theta: "depth") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a θ without a why") do
      conn.transaction { chapter(position: 4, theta: "depth", set_by: "operator") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a blank why is no why") do
      conn.transaction { chapter(position: 5, theta: "depth", set_by: "operator", reason: "   ") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a why without a θ") do
      conn.transaction { chapter(position: 6, reason: "orphan why") }
    end
    assert_raises(Sequel::CheckConstraintViolation, "a θ outside the dial") do
      conn.transaction { chapter(position: 7, theta: "sideways", set_by: "operator", reason: "x") }
    end
  end

  # ── the routing vocabulary's closure (the CHECKs' law, as code) ────────

  # The retired table's CHECKs enforced the vocabulary closure row by row; the
  # I68 cutover carries the SAME law as code: every one of the 104 live rules'
  # from/event/to/exit sits in `Kquest::Routing::Vocabulary` (whose EXIT_LABELS
  # keep I47's two — theta-band-handoff, map-promote — in their landed place),
  # and every theta-band-handoff hand-off targets a stored phase kind (BRIEF
  # §4.2 — the hand-off never mints a kind).
  def test_the_routing_vocabulary_closes_over_every_live_rule
    rules = Kquest::Routing::RULES
    assert_equal(104, rules.size, "the live rule census")
    rules.each do |rule|
      assert(Kquest::Routing::Vocabulary::FROM_PHASES.include?(rule.from),
             "#{rule.ordinal} #{rule.name}: the from leg is vocabulary")
      assert(Kquest::Routing::Vocabulary::EVENTS.include?(rule.event),
             "#{rule.ordinal} #{rule.name}: the event leg is vocabulary")
      assert(Kquest::Routing::Vocabulary::TARGETS.include?(rule.to),
             "#{rule.ordinal} #{rule.name}: the target is vocabulary")
      assert(Kquest::Routing::Vocabulary::EXIT_LABELS.include?(rule.exit),
             "#{rule.ordinal} #{rule.name}: the exit label is vocabulary")
    end
    rules.select { |r| r.exit == "theta-band-handoff" }.each do |rule|
      assert(Kquest::Routing::Vocabulary::PHASE_KINDS.include?(rule.to),
             "#{rule.name}: the hand-off targets a stored phase kind (§4.2)")
    end
  end

  # The widened vocabulary's landed ORDER, as code: I47's two in their place
  # (after the base's 26), I56's two behind them — and the migration's own up
  # list APPENDS exactly the two (widened only: the retired mint labels stay
  # admitted in its list; history is never pruned).
  def test_the_widened_labels_keep_their_landed_place_in_the_code_vocabulary
    labels = Kquest::Routing::Vocabulary::EXIT_LABELS
    assert_equal(45, labels.size, "the whole list, as code — the CHECK's 45 labels")
    assert_equal(%w[theta-band-handoff map-promote], labels[26, 2],
                 "I47's two, appended in that order after the base's 26")
    assert_equal(%w[map-empty-exit staged-wait], labels[28, 2],
                 "I56's two, in their landed place behind them")
    up_labels = migration_sql(:up).split("ARRAY[").last.scan(/'([a-z0-9-]+)'::text/).flatten
    assert_equal(%w[theta-band-handoff map-promote], up_labels.last(2),
                 "the migration's own up list APPENDS exactly the two labels")
    assert_equal(28, up_labels.size, "the widened list is the base's 26 + I47's two")
    assert_empty(%w[budget-done explore-build survey-build] - up_labels,
                 "the retired mint labels stay ADMITTED in the migration's own list")
  end

  # The honest down restores the base's 26-label list, unwinds the chapter's
  # provenance CHECK too, and unwinds θ BEFORE it restores mode (the down's
  # landed order).
  def test_the_down_restores_the_base_labels_and_unwinds_theta_first
    down_sql = migration_sql(:down)
    restored = down_sql.split("ARRAY[")[1].scan(/'([a-z0-9-]+)'::text/).flatten
    assert_equal(26, restored.size, "the down restores the base's 26 labels")
    assert_empty(%w[theta-band-handoff map-promote] & restored,
                 "the restored list keeps none of I47's two (the down is the widening's inverse)")
    assert_includes(down_sql, "ck_chapters_theta_provenance",
                    "the chapter's provenance CHECK unwinds too")
    assert_operator(down_sql.index("ALTER TABLE quests DROP COLUMN theta;"),
                    :<, down_sql.index("ADD COLUMN mode"),
                    "θ unwinds BEFORE mode is restored")
  end

  # The ENTRY EDGE reads θ (BRIEF §6 L5 — θ is read at EVERY boundary, the
  # entry edge included): the three briefing hand-offs' guards name the band
  # the resolved θ selects; the decompose block's θ rows read it too, and
  # nine live rows carry the band re-route label.
  def test_the_entry_edge_and_the_decompose_rows_read_quest_theta
    assert_equal("agenda_staged AND quest_theta = balanced",
                 Kquest::Routing::RULES.find { |r| r.ordinal == 3 }.guard,
                 "balanced → settle, at the entry edge")
    assert_equal("agenda_staged AND quest_theta = depth",
                 Kquest::Routing::RULES.find { |r| r.ordinal == 13 }.guard,
                 "depth → corroborate, at the entry edge")
    assert_equal("agenda_staged AND quest_theta = breadth",
                 Kquest::Routing::RULES.find { |r| r.ordinal == 23 }.guard,
                 "breadth → explore, at the entry edge")
    bands = [45, 46, 47].map { |o| Kquest::Routing::RULES.find { |r| r.ordinal == o } }
    assert_equal(%w[settle corroborate explore], bands.map(&:to),
                 "the post-agenda hand-off names the band the resolved θ selects")
    assert_equal(%w[autonomy-handoff autonomy-handoff autonomy-handoff], bands.map(&:exit),
                 "the decompose block keeps its OWN hand-off label — theta-band-handoff " \
                 "would name a θ these rows do not read (I57)")
    assert_empty(bands.map(&:from) - Kquest::Routing::Vocabulary::PHASE_KINDS,
                 "the hand-offs' from legs are stored kinds")
    assert_equal(9, Kquest::Routing::RULES.count { |r| r.exit == "theta-band-handoff" },
                 "nine live rows carry the band re-route label")
  end

  # The dial's values are the evaluator's literal words (the guard's RHS
  # resolves each to itself), and the four vocabularies keep the retired
  # CHECKs' list sizes.
  def test_the_dial_values_are_the_evaluators_literal_words
    words = Kquest::Routing::LITERAL_WORDS
    assert_empty(THETA_LABELS - words, "the three θ values are literal words")
    assert_empty(STOP_LABELS - words, "the two stop values are literal words")
    assert_equal([15, 8, 14, 45],
                 [Kquest::Routing::Vocabulary::FROM_PHASES.size,
                  Kquest::Routing::Vocabulary::EVENTS.size,
                  Kquest::Routing::Vocabulary::TARGETS.size,
                  Kquest::Routing::Vocabulary::EXIT_LABELS.size],
                 "the four retired CHECKs' list sizes, as code")
  end

  # ── the honest down, asserted over the migration's own SQL text ──────

  def test_the_down_block_carries_the_precedents_own_mode_ddl
    precedent_up = base_migration(:up, PRECEDENT)
    mine_down = migration_sql(:down)
    [%q{ALTER TABLE quests ADD COLUMN mode text NOT NULL DEFAULT 'report';},
     %q{ADD CONSTRAINT ck_quests_mode CHECK ((mode = ANY (ARRAY['report'::text, 'depth'::text, 'breadth'::text, 'library'::text])));}].each do |stmt|
      assert_includes precedent_up, stmt, "the precedent's own statement"
      assert_includes mine_down, stmt, "the honest down restores it VERBATIM (#{stmt[0, 40]}…)"
    end
  end

  def test_the_migration_is_recorded_and_the_dump_carries_it
    n = conn.fetch("SELECT count(*) AS n FROM schema_migrations WHERE filename = ?", MIGRATION).first.fetch(:n)
    assert_equal 1, n
    dump = File.read(File.join(repo_root, "config/db/structure.sql"))
    assert_includes dump, "('20261207120000_theta_replaces_mode.rb'),",
                    "the iteration's own migration row is in the dump (I48's question_tree follows it)"
    assert_includes dump, "CONSTRAINT ck_quests_theta CHECK"
    assert_includes dump, "CONSTRAINT ck_chapters_theta_provenance CHECK"
    refute_includes dump, "ck_quests_mode", "the committed dump carries no retired CHECK"
    refute_includes dump, "mode text DEFAULT 'report'", "the committed dump carries no retired column"
  end
end

Minitest.after_run { puts "THETA_SCHEMA_OK" }

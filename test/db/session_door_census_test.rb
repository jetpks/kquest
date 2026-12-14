# frozen_string_literal: true

require_relative "../test_helper"

# THE DOOR AUDIT, FROZEN AND MACHINE-CHECKED (I53 `creation-door`, Spec §S3.3,
# Grounds §G5; AC5).
#
# The rule the table freezes (§S4): a door that opens a session a WORKER may
# have to serve passes a CONVERSATIONAL token (`briefing` | `repair` — the only
# sessions the launcher selects and the runner serves, `BriefingState::
# CONVERSATIONS`); a door that opens one only to hold the write gate for its own
# tool calls passes `operator_write`. The one row that disagreed was the
# creation door's, and it stopped the operator's product.
#
# THIS TEST READS SOURCE TEXT, and says so: it is a TRIPWIRE over the
# `(path, purpose-token)` pairs, so a moved token, a removed site or a NEW site
# whose verdict nobody wrote down fails here, naming the offending row. It
# claims no understanding of English — the table's "the door's own sentence"
# column is prose the architect reads at the freeze — and it is not the
# behavioural proof: that a conversational token summons a worker and an inert
# one does not is AC1/AC2/AC4's (`creation_door_purpose_test.rb`,
# `creation_door_exchange_test.rb`).
#
# SCOPE, DECLARED RATHER THAN IMPLIED. The unit is a DOOR — a call of
# `OperatorWrite.open_session!`, the one place a door names a contract. The scan
# covers the four PRODUCTION roots (`lib/ slices/ app/ script/`; the landed
# five-root census beside this file, `session_purpose_schema_test.rb:197-260`,
# also scans `test/` for the keyword law — here `test/` would only find the
# suite's own wrappers). Five production sites call the supervisor's `launch`
# DIRECTLY and are not doors (`operator_write.rb:119` — the mechanism inside
# `open_session!` itself; `phase_runner.rb:275` and `ladder.rb:207` — the
# autonomous loop's `phase` sessions; `script/headless_engine_run.rb:97` and
# `script/scripted_quest_run.rb:280` — the rigs); Grounds §G5's scope note names
# them, and they are why this scan matches `open_session!(` and NOT `launch(`
# (which would read 20 here).
#
# EXCLUSIONS, each with its reason (an unexplained exclusion is how a census
# rots) — the landed census's list, narrowed to this unit:
#   1. COMMENTS — prose about a door is not a call site;
#   2. METHOD DEFINITIONS — `def open_session!(` / `def self.open_session!(`
#      declare the keyword (the landed census asserts that separately), they do
#      not pass it;
#   3. `Queries::OperatorCompletion.open_session!` — a DIFFERENT method with a
#      different signature that fixes its own token internally; its ONE caller
#      (`script/link_claims_to_chapters.rb:35`) is table row 15, carried below
#      with its reason so the exclusion is visible, never silent.
class SessionDoorCensusTest < Minitest::Test
  ROOTS = %w[lib slices app script].freeze
  VOCABULARY = %w[briefing repair operator_write].freeze

  # THE FROZEN TABLE (Grounds §G5, rows 1-14), `[path, purpose-token]`, read at
  # `47e4ba8` and re-read by hand: exactly one row disagreed with its own
  # comment and was fixed by this iteration (row 1, the creation door).
  DOORS = [
    ["app/actions/dashboard/create_quest.rb", "briefing"], # 1 — fixed here (was operator_write)
    ["lib/kquest/queries/operator_completion.rb", "operator_write"], # 5 — the one-off wrapper
    ["lib/kquest/ui/operator_write.rb", "repair"], # 4 — pause_and_open_repair_session!
    ["script/embed_skeleton.rb", "operator_write"], # 13
    ["script/propose_chapter_adjacency.rb", "operator_write"], # 14
    ["slices/graph/actions/conflict_hypothesis.rb", "operator_write"], # 11
    ["slices/graph/actions/conflicts_create.rb", "operator_write"], # 12
    ["slices/graph/actions/frontier_add.rb", "operator_write"], # 10
    ["slices/quest/actions/briefing_session.rb", "briefing"], # 2
    ["slices/quest/actions/console_repair_session_open.rb", "repair"], # 3
    ["slices/reports/actions/report_bind.rb", "operator_write"], # 6
    ["slices/reports/actions/report_draft.rb", "operator_write"], # 7
    ["slices/reports/actions/report_flip.rb", "operator_write"], # 8
    ["slices/reports/actions/report_import_mark.rb", "operator_write"], # 9
  ].freeze

  # Row 15 of the table: the DELEGATING caller. `OperatorCompletion.open_session!`
  # is a different method (`(conn:, quest:)`) that supplies `operator_write`
  # itself — the effective token is row 5's, so this caller is represented (its
  # exclusion cannot hide a silent door) and never scanned as a door.
  DELEGATING_CALLER = {
    path: "script/link_claims_to_chapters.rb",
    call: "OperatorCompletion.open_session!",
    reason: "delegates to Queries::OperatorCompletion.open_session!, which fixes " \
            "purpose: operator_write at its own call (table row 5)",
  }.freeze

  def repo_root = File.expand_path("../..", __dir__)

  # [path, token] for every real DOOR call site, in path order. A non-literal
  # token (never present today) is reported as its raw expression so the failure
  # names what the table must be taught, rather than silently skipping it.
  def door_call_sites
    sites = []
    ROOTS.each do |root|
      Dir[File.join(repo_root, root, "**", "*.rb")].sort.each do |path|
        text = File.read(path)
        text.scan(/open_session!\(/) do
          m = Regexp.last_match
          line_start = text.rindex("\n", m.begin(0)) || 0
          prefix = text[line_start...m.begin(0)]
          next if prefix.include?("#")                       # 1. a comment
          next if prefix.rstrip.end_with?("def", "def self.") # 2. a definition
          next if prefix.rstrip.end_with?("OperatorCompletion.") # 3. the delegating caller

          expr = balanced_call(text, text.index("(", m.begin(0)))
          next if expr.nil?

          sites << [path.delete_prefix("#{repo_root}/"), token_in(expr)]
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

  # The door's token as transcribed; a call whose `purpose:` is not a literal
  # reads as the raw argument text (`` and fails the table comparison loudly).
  def token_in(expr)
    expr[/purpose:\s*"([a-z_]+)"/, 1] || expr[/(purpose:[^,)]+)/, 1].to_s.strip
  end

  # ── the frozen set ─────────────────────────────────────────────────────

  def test_the_door_tokens_equal_the_frozen_audit_table
    scanned = door_call_sites

    missing = DOORS - scanned
    unexpected = scanned - DOORS
    assert_empty(
      missing.map { |path, token| "IN THE TABLE, NOT IN THE TREE: #{path} -> #{token.inspect}" } +
      unexpected.map { |path, token| "IN THE TREE, NOT IN THE TABLE: #{path} -> #{token.inspect}" },
      "the audit's set identity (Grounds §G5) — a moved token, a removed door or a new door " \
      "must be written down with its verdict, not discovered later"
    )

    # A SET compared to a set, never a floor: a fifteenth site must be added to
    # the table with its verdict, which is the point of freezing it.
    assert_equal 14, scanned.size,
                 "fourteen OperatorWrite.open_session! sites (rows 1-14 of Grounds §G5)"
    assert_equal DOORS.size, DOORS.uniq.size, "the table itself carries no duplicate row"

    scanned.each do |path, token|
      assert_includes VOCABULARY, token,
                      "#{path} passes purpose #{token.inspect} — `phase` is the autonomous loop's " \
                      "token and never a door's (ck_sessions_purpose_driver)"
    end

    # The one row this iteration repaired, asserted as its own reading: the
    # creation door says `briefing`, and that is the only disagreement the
    # audit found (no row is "disagree — owed").
    assert_equal ["app/actions/dashboard/create_quest.rb", "briefing"],
                 scanned.find { |path, _| path == "app/actions/dashboard/create_quest.rb" }
  end

  def test_the_delegating_caller_is_represented_and_never_scanned_as_a_door
    text = File.read(File.join(repo_root, DELEGATING_CALLER.fetch(:path)))

    assert_includes text, DELEGATING_CALLER.fetch(:call),
                    "table row 15's caller still exists — if it moved, the table moves with it"
    refute(door_call_sites.any? { |path, _| path == DELEGATING_CALLER.fetch(:path) },
           "the delegating caller is excluded BY the declared reason: " \
           "#{DELEGATING_CALLER.fetch(:reason)}")
  end
end

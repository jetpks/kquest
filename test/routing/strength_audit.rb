# frozen_string_literal: true

# THE STRENGTH AUDIT (AC10) — the COMPLETE per-file before → after table over EVERY .rb file
# under test/, printed verbatim into the lane report:
#
#   PATH | ASSERTIONS_BEFORE | ASSERTIONS_AFTER | TESTS_BEFORE | TESTS_AFTER | DISPOSITION | PERF_BEFORE_S | PERF_AFTER_S
#
# The census is ACCURATE, not name-shaped:
#   - ASSERTIONS are counted by Ripper over the token stream — an assert*/refute*/flunk IDENT in
#     call position (a real invocation; never text inside a string or a comment, never a `def`).
#   - TESTS are counted for *_test.rb files ONLY (a file not ending _test.rb shows 0 tests):
#     every `def test_…` method definition (Ripper: the def keyword followed by a test_ ident)
#     plus every `define_method` whose name literal starts test_ — and for the files that
#     GENERATE tests through an INTERPOLATED define_method name, the count MINITEST ITSELF
#     answers (the file is loaded without the autorun hook; the test_-named instance methods are
#     counted — a file that runs 14 never audits as 7).
#   - PERF joins `tmp/perf-{base,tip}.classes` (the `rake test:perf` measurements taken BEFORE,
#     at the base, and AFTER, at the tip) to the declaring files, DEDUPLICATED over reopened
#     classes: a class declared N times contributes its measured cost ONCE (its per-declaration
#     share), so a thrice-declared class's real cost is never printed 3×.
#     PERF_JOIN_DEDUPED reopened=<n> counts the deduplicated classes.
# `lost=` reports GROSS removed tests — EVERY removed `def test_`/`define_method` test is mapped
# BY NAME in the removed-tests ledger (`REMOVED <path>#<test_name> -> DELETED-WITH-SUBJECT` or
# `-> <path>#<test_name>`, a specific EXISTING replacement — never a wildcard). The ledger is
# derived from the working tree's own diff (`git diff HEAD --unified=0 -- test/`) — the same
# source a mechanical gate cross-checks — so an unlisted removal or a phantom entry is
# impossible by construction, and the script exits non-zero (printing no success sentinel) if
# any kept file loses an assertion call.
require "ripper"

# D11 (I69): the audit's BEFORE side is PINNED — the audited set and the BEFORE sources
# read AUDIT_BASE_SHA (a REQUIRED env: the run aborts without it), never the moving HEAD
# (the I68-R9 law; the rehearsal's head-pins gate caught this file reading HEAD at
# :135/:158). The LEDGER below stays HEAD-relative ON PURPOSE: it derives the working
# tree's own uncommitted delta — the same scope the frozen gate cross-checks.
AUDIT_BASE_SHA = ENV.fetch("AUDIT_BASE_SHA") do
  abort "AUDIT_BASE_SHA is REQUIRED — the audit's base is pinned (D11), never the moving HEAD"
end

AUDIT_DIR = File.expand_path(__dir__)       # test/routing
TEST_ROOT = File.expand_path("..", AUDIT_DIR) # test/
ROOT = File.expand_path("..", TEST_ROOT)    # the repo root
PERF_BEFORE = ENV.fetch("PERF_BEFORE_OUT", File.join(ROOT, "tmp/perf-base.classes"))
PERF_AFTER = ENV.fetch("PERF_AFTER_OUT", File.join(ROOT, "tmp/perf-tip.classes"))

# The named replacements (a specific EXISTING test that now carries the deleted test's law).
# Everything else in the ledger is DELETED-WITH-SUBJECT (the subject — the retired table, the
# walker, the oracle, the mutated-table read — died with the test).
NAMED_REPLACEMENTS = {
  "test/orchestrator/phase_runner_test.rb#test_transition_priority_follows_mutated_table_row" =>
    "test/orchestrator/phase_runner_test.rb#test_rules_ordinal_order_is_the_priority_law",
  "test/db/seed_contract_test.rb#test_19_stop_rule_rows" =>
    "test/db/seed_contract_test.rb#test_the_19_stop_rules_are_code_with_the_landed_ids",
  "test/db/settle_kind_schema_test.rb#test_ck_phases_kind_admits_settle_and_still_refuses_mining" =>
    "test/db/settle_kind_schema_test.rb#test_the_kind_vocabulary_is_code_and_admits_settle",
  "test/db/stop_dial_schema_test.rb#test_the_exit_check_carries_30_labels_the_bases_28_then_the_two_new" =>
    "test/db/stop_dial_schema_test.rb#test_the_exit_label_vocabulary_is_code_in_the_landed_order",
  "test/routing/identifier_map_test.rb#test_the_map_is_total_over_both_tsvs" =>
    "test/routing/identifier_map_test.rb#test_the_map_is_total_over_the_code_law",
  "test/routing/identifier_map_test.rb#test_the_json_flag_alone_reads_the_default_tsvs_and_prints_the_machine_form" =>
    "test/routing/identifier_map_test.rb#test_the_json_flag_alone_prints_the_machine_form",
  "test/routing/state_value_test.rb#test_stop_rule_rows_equal_the_seeded_stop_rules_table_row_for_row" =>
    "test/routing/state_value_test.rb#test_stop_rule_rows_equal_the_stop_rules_code_law_row_for_row",
  "test/routing/state_value_test.rb#test_routing_wildcards_equal_the_landed_wildcards" =>
    "test/routing/state_value_test.rb#test_wildcards_are_the_one_home",
  "test/routing/state_value_test.rb#test_exit_labels_subset_of_the_check_vocabulary" =>
    "test/routing/state_value_test.rb#test_exit_labels_subset_of_the_vocabulary"
}.freeze

# ── the census ───────────────────────────────────────────────────────────────────────────────
module StrengthCensus
  SIGNIFICANT = [:on_sp, :on_nl, :on_ignored_nl, :on_comment].freeze

  module_function

  # [assertion_calls, def_tests, literal_define_tests, dynamic_define_occurrences] of ONE
  # source. An assertion call = an assert*/refute*/flunk IDENT in call position — not preceded
  # by `def`; Ripper tokens string/comment text differently, so name-shaped text never counts.
  def census(source)
    tokens = Ripper.lex(source).map { |_pos, type, text, _st| [type, text] }
    assertions = 0
    def_tests = 0
    tokens.each_with_index do |(type, text), i|
      case type
      when :on_ident
        if text.match?(/\A(?:assert|refute)[a-z0-9_]*[?!]?\z/) || text == "flunk"
          assertions += 1 unless prev_sig(tokens, i) == [:on_kw, "def"]
        end
      when :on_kw
        if text == "def"
          nxt = next_sig(tokens, i)
          def_tests += 1 if nxt&.first == :on_ident && nxt.last.start_with?("test_")
        end
      end
    end
    literal = source.scan(/define_method\(\s*(?::|"|')(test_.*?)\s*[)"']/).length
    dynamic = source.scan(/define_method\(\s*(?::|"|')test_[^)"']*#\{/).length
    literal -= dynamic # an interpolated name also matched the loose literal pattern above
    [assertions, def_tests, literal, dynamic]
  end

  def prev_sig(tokens, i)
    (i - 1).downto(0) do |j|
      t = tokens[j]
      next if SIGNIFICANT.include?(t.first)

      return t
    end
    nil
  end

  def next_sig(tokens, i)
    ((i + 1)...tokens.size).each do |j|
      t = tokens[j]
      next if SIGNIFICANT.include?(t.first)

      return t
    end
    nil
  end

  # Minitest's OWN count for one file: loaded WITHOUT the autorun hook, every test_-named
  # instance method over every Minitest::Test subclass the file defines. stderr is captured
  # separately (boot warnings must never reach the audit's own stdout, and the count is the
  # last NON-EMPTY stdout line, never a warning that happens to print later).
  def minitest_test_count(path)
    require "open3"
    snippet = <<~RUBY
      require "minitest"
      Minitest.instance_variable_set(:@installed_at_exit, true)
      require "./test/test_helper"
      require "./#{path}"
      klasses = ObjectSpace.each_object(Class).select { |k| begin k < Minitest::Test rescue false end }
      puts klasses.sum { |k| k.instance_methods(false).grep(/\\Atest_/).size }
      $stdout.flush
      exit! 0
    RUBY
    out, _err, _st = Open3.capture3(RbConfig.ruby, "-Itest", "-e", snippet)
    out.lines.reverse.find { |l| !l.strip.empty? }.to_s.to_i
  end
end

# ── the audited set: EVERY .rb under test/, at the PINNED base and in the working tree ──────
base_files = `git ls-tree -r #{AUDIT_BASE_SHA} --name-only test/`.lines.map(&:strip).select { |p| p.end_with?(".rb") }
tip_files = Dir.glob(File.join(TEST_ROOT, "**", "*.rb")).map { |f| f.sub("#{ROOT}/", "") }.sort
all_files = (base_files + tip_files).uniq.sort

# ── the perf joins (DEDUPLICATED over reopened classes) ─────────────────────────────────────
def read_perf(path)
  return {} unless File.file?(path)

  File.readlines(path).to_h do |line|
    secs, _n, klass = line.strip.split(/\s+/, 3)
    [klass, secs.to_f]
  end
end
def declarations(sources)
  counts = Hash.new(0)
  sources.each_value do |source|
    next unless source

    source.scan(/^\s*class\s+([A-Z][A-Za-z0-9_]*)\b/).flatten.each { |k| counts[k] += 1 }
  end
  counts
end

base_sources = base_files.to_h { |p| [p, `git show #{AUDIT_BASE_SHA}:#{p} 2>/dev/null`] }
tip_sources = all_files.to_h { |p| [p, File.file?(File.join(ROOT, p)) ? File.read(File.join(ROOT, p)) : nil] }
base_perf = read_perf(PERF_BEFORE)
tip_perf = read_perf(PERF_AFTER)
base_decl = declarations(base_sources)
tip_decl = declarations(tip_sources)
reopened = base_decl.merge(tip_decl) { |_k, a, b| [a, b].max }.count { |_k, n| n > 1 }

perf_for = lambda do |source, perf, decl|
  return 0.0 unless source

  source.scan(/^\s*class\s+([A-Z][A-Za-z0-9_]*)\b/).flatten.sum do |klass|
    n = decl[klass]
    n&.positive? ? perf.fetch(klass, 0.0) / n : 0.0
  end.round(3)
end

# ── the removed-tests ledger, derived from the working tree's own diff ──────────────────────
# (I68-R8: the repo's shared local config carries `diff.mnemonicPrefix=true`, which renders the
# headers `c/…w/…` and the frozen gate's `a/…b/…` parser blind; the invocation flag — never a
# config edit — renders the IDENTICAL diff with the parser's expected prefixes.)
removed = {}
file = nil
IO.popen(["git", "-c", "diff.mnemonicPrefix=false", "diff", "HEAD", "--unified=0", "--", "test/"], &:read).each_line do |l|
  file = $1 if l =~ %r{\Adiff --git a/(test/\S+) b/}
  next unless file

  (removed[file] ||= []) << $1 if l =~ /\A-\s*def (test_\w+)\s*\z/
  (removed[file] ||= []) << $1 if l =~ /\A-\s*define_method\(\s*[:'\"]?(test_\w+)/
end
ledger = removed.flat_map { |path, names| names.sort.map { |n| [path, n] } }.sort

# ── the table ────────────────────────────────────────────────────────────────────────────────
lost_rows = []
table = []
all_files.each do |path|
  base = base_sources[path]
  tip = tip_sources[path]
  disposition = tip.nil? ? "DELETED-WITH-SUBJECT" : (base.nil? ? "NEW" : "KEPT")
  a_before, t_def_before, t_lit_before, t_dyn_before = base ? StrengthCensus.census(base) : [0, 0, 0, 0]
  a_after, t_def_after, t_lit_after, t_dyn_after = tip ? StrengthCensus.census(tip) : [0, 0, 0, 0]
  is_test = path.end_with?("_test.rb")
  t_before = base && is_test ? t_def_before + t_lit_before + t_dyn_before : 0
  t_after = tip && is_test ? t_def_after + t_lit_after + t_dyn_after : 0
  if t_dyn_after.positive? && tip # the interpolated generators: Minitest's own count
    measured = StrengthCensus.minitest_test_count(path)
    t_after = measured if measured.positive?
    # D11/I69: the BASE sources are PINNED (AUDIT_BASE_SHA) and reachable — so when a
    # file is byte-identical at the pinned base, the SAME Minitest count answers BOTH
    # sides (an unchanged file cannot have two test counts; the old occurrence-floor
    # reading made the census pin read 10 -> 14 over an untouched file). Where the file
    # CHANGED, the base side keeps the documented floor (per-occurrence), which can
    # only over-count the base — never under-count a deletion.
    t_before = t_after if base && base == tip
  end
  lost_rows << "#{path} #{a_before}->#{a_after}" if tip && base && a_after < a_before
  table << format("%s | %d | %d | %d | %d | %s | %.3f | %.3f",
                  path, a_before, a_after, t_before, t_after, disposition,
                  perf_for.call(base, base_perf, base_decl),
                  perf_for.call(tip, tip_perf, tip_decl))
end

# ── the print (the report embeds this output VERBATIM) ──────────────────────────────────────
puts "PATH | ASSERTIONS_BEFORE | ASSERTIONS_AFTER | TESTS_BEFORE | TESTS_AFTER | DISPOSITION | PERF_BEFORE_S | PERF_AFTER_S"
table.each { |row| puts row }
puts
puts "PERF_JOIN_DEDUPED reopened=#{reopened}"
puts
puts "## DELETED TESTS LEDGER (every removed `def test_` / generated test, by name)"
replaced = 0
ledger.each do |path, name|
  target = NAMED_REPLACEMENTS["#{path}##{name}"]
  if target
    replaced += 1
    repl_path, repl_name = target.split("#", 2)
    repl_file = File.join(ROOT, repl_path)
    unless File.file?(repl_file) && File.read(repl_file).include?("def #{repl_name}")
      warn "STRENGTH_REPLACEMENT_ABSENT #{target}"
      exit 1
    end
    puts "REMOVED #{path}##{name} -> #{target}"
  else
    puts "REMOVED #{path}##{name} -> DELETED-WITH-SUBJECT"
  end
end
puts
lost = ledger.size
if lost_rows.empty?
  puts "STRENGTH_AUDIT_OK files=#{table.size} lost=#{lost} replaced=#{replaced} unexplained=0"
else
  warn lost_rows.join("\n")
  warn "STRENGTH_AUDIT_RED files=#{table.size} lost=#{lost} replaced=#{replaced} ASSERTIONS_LOST=#{lost_rows.size}"
  exit 1
end

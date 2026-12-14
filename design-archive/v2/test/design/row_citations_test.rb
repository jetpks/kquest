# frozen_string_literal: true

require_relative "../test_helper"

# I45 `citation-class-closure` — THE CORPUS-WIDE ROW-CITATION SCAN.
#
# A transition row's ordinal is its file position (`config/db/seeds.rb`:
# `ordinal: i + 1` over `config/db/seeds/transitions.tsv`), never its
# identity: ONE insertion renumbers every row below it, and the design
# corpus's prose cites rows by ordinal. Nothing else reads those prose
# numbers — `check-transitions.sh` reads the seeds, the census tests read the
# TSVs — so a renumbering drifted in silence, and three successive repairs
# each caught only the citations its own freeze had measured. The rule this
# test exists to make loud:
#
#   ADD A ROW → RE-CHECK EVERY PROSE ORDINAL.
#
# It scans the WHOLE corpus, not an enumerated list of sites: every
# `design/**/*.md` and every `design/**/artifacts/*.tsv`, in three forms —
# `ordinal N` / `ordinals N–M` (bold-marked and comma-list variants included),
# `rows N` / `rows N, M`, and the backticked row-shape idiom
# ``… → <phase>` (N)`. Comma lists expand; en-dash ranges expand
# inclusively; a match followed by a count noun ("rows 62 rules") is a count,
# not a citation; `0` is not an ordinal (`i + 1`).
#
# It has three parts:
#   1. THE PIN (`PIN`): ordinal -> (from_phase, event, to_phase,
#      phase_kind_exit), compared against the LIVE `phase_transitions` table
#      (never a copy of the TSV). EVERY scanned hit must name a pinned row
#      whose live tuple equals the pin — so an insertion, a deletion or a
#      reroute fails here naming each citation it staled, and a citation to an
#      ordinal that does not exist fails as "NO PINNED ROW".
#   2. THE CENSUS (`CITED`): file -> the sorted ordinals its prose cites, WITH
#      REPETITION. The scan's own snapshot, generated from the tree (never
#      hand-typed). It must equal the scan exactly, so a hand-edited token, a
#      stale one, or a newly landed citation is loud at its own `file:line`.
#      The COUNTS are load-bearing: I06 states "Rows 1–54" and "rows 55–62",
#      so its SET is 1..62 no matter which token a sentence carries — only
#      repetition can tell that `(56)` was edited to `(51)`.
#   3. THE ALLOWLIST (`ALLOW`): the non-citation look-alikes, one frozen
#      literal and one reason each. Every entry must occur EXACTLY ONCE in its
#      file, so an exemption cannot outlive the prose that needed it, and a
#      hit outside the allowlist cannot be exempted by silence.
#
# The ordinals are position-dependent and the corpus cites them in prose; no
# other reader exists. This test is that reader.
class RowCitationsTest < Minitest::Test
  REPO_ROOT = File.expand_path("../..", __dir__)

  # The corpus under the scan: every design document and every artifact TSV.
  GLOB = ["design/**/*.md", "design/**/artifacts/*.tsv"].freeze

  # The frozen scan rule (see the class comment). A range `N-M` (en dash)
  # expands inclusively; ordinals are positive (`i + 1`), so a bare `0` a
  # sentence happens to carry is not a citation.
  ITEM = /\d+(?:\s*[\u2013-]\s*\d+)?/
  EXPR = /#{ITEM}(?:\s*,\s*#{ITEM})*/
  COUNT_TAIL = /\A\s+(rows|rules|lines|migrations|keys|stubs|records|sites)\b/

  # The three citation forms the corpus uses. The third is anchored on the
  # transition arrow: `… → <phase>` (N) is the corpus's backticked row-shape
  # idiom, while a code span WITHOUT the arrow followed by a parenthetical is
  # a config value (`engine.transport_retry_cap` (3)) — 34 such hits corpus-
  # wide, none a citation, so the arrow is what separates them.
  FORMS = [
    ["ordinal", /\bordinals?\s+\**\s*(#{EXPR})/i],
    ["row", /\brows?\s+\(?\s*(#{EXPR})/i],
    ["arrow", /→[^`]*`\s*\(\s*(#{EXPR})/]
  ].freeze

  # The frozen allowlist: (file, literal, reason). Each literal is present
  # exactly once in its file; nothing else is exempt.
  ALLOW = [
    { file: "design/I02-cross-quest/DESIGN.md",
      literal: "Ordinals 1..N are reserved for it.",
      why: "report staging ordinals (the C<n> corpus index), not transition ordinals" },
    { file: "design/I05-tool-surface/artifacts/fixtures/claim_add.md",
      literal: "index row 2752 > btree v4 max 2704",
      why: "a B-tree page bound in a frozen tool fixture, not a transition row" },
    { file: "design/I08-app-architecture/DESIGN.md",
      literal: "what replaced it (§5 row 5)",
      why: "§5's truth-table row number, not a transition row" },
    { file: "design/I08-app-architecture/DESIGN.md",
      literal: "a job that did not run (§5 row 5)",
      why: "§5's truth-table row number, not a transition row" }
  ].freeze

  # The pinned map — the live table as the corpus cites it.
  PIN = {
    1  => %w[briefing-init budget_exhausted paused pause-and-present],
    2  => %w[briefing-init phase_cap paused pause-and-present],
    3  => %w[briefing-init phase_complete settle autonomy-handoff],
    4  => %w[settle phase_complete settle settle-repeat],
    5  => %w[settle phase_complete synthesis queue-drained-exit],
    6  => %w[briefing-init phase_complete corroborate autonomy-handoff],
    7  => %w[corroborate phase_complete corroborate corroborate-repeat],
    8  => %w[corroborate phase_complete synthesis queue-drained-exit],
    9  => %w[briefing-init phase_complete explore autonomy-handoff],
    10 => %w[explore phase_complete explore explore-repeat],
    11 => %w[explore phase_complete explore explore-build],
    12 => %w[explore budget_exhausted quest-done budget-done],
    13 => %w[explore phase_cap paused pause-and-present],
    14 => %w[briefing-init phase_complete survey autonomy-handoff],
    15 => %w[survey phase_complete survey survey-repeat],
    16 => %w[survey phase_complete survey survey-build],
    17 => %w[survey budget_exhausted quest-done budget-done],
    18 => %w[survey phase_cap paused pause-and-present],
    19 => %w[decompose phase_complete decompose counter-exit],
    20 => %w[decompose phase_complete decompose counter-exit],
    21 => %w[decompose phase_complete settle autonomy-handoff],
    22 => %w[decompose phase_complete decompose counter-exit],
    23 => %w[decompose phase_complete corroborate autonomy-handoff],
    24 => %w[decompose phase_complete explore autonomy-handoff],
    25 => %w[decompose phase_complete survey autonomy-handoff],
    26 => %w[decompose phase_complete decompose counter-exit],
    27 => %w[decompose phase_complete frontier-build mass-floor-gate],
    28 => %w[decompose phase_complete descent mass-decay-armed],
    29 => %w[decompose phase_complete synthesis route-to-synthesis],
    30 => %w[frontier-build phase_complete decompose counter-exit],
    31 => %w[frontier-build phase_complete frontier-build mass-floor-gate],
    32 => %w[frontier-build phase_complete descent mass-decay-armed],
    33 => %w[frontier-build phase_complete synthesis route-to-synthesis],
    34 => %w[descent phase_complete synthesis mass-decay-primary],
    35 => %w[descent phase_complete descent-drain drain-entry],
    36 => %w[descent-drain phase_complete decompose counter-exit],
    37 => %w[descent-drain phase_complete synthesis drained-exit],
    38 => %w[descent-drain phase_complete descent-drain drain-repeat],
    39 => %w[descent-drain phase_complete synthesis plateau-cut-backstop],
    40 => %w[descent phase_complete synthesis plateau-cut-backstop],
    41 => %w[descent phase_complete decompose counter-exit],
    42 => %w[descent phase_complete synthesis drained-exit],
    43 => %w[descent phase_complete frontier-build mass-floor-gate],
    44 => %w[descent phase_complete descent descent-repeat],
    45 => %w[synthesis phase_complete verification citation-coverage-exit],
    46 => %w[verification phase_complete quest-done verification-terminal],
    47 => %w[verification verification_failed paused rework-pause],
    48 => %w[remediate phase_complete decompose remediated-return],
    49 => %w[remediate phase_complete synthesis remediated-return],
    50 => %w[remediate phase_complete verification remediated-return],
    51 => %w[remediate phase_complete frontier-build remediated-return],
    52 => %w[remediate phase_complete descent remediated-return],
    53 => %w[remediate phase_complete descent-drain remediated-return],
    54 => %w[decompose budget_exhausted paused pause-and-present],
    55 => %w[any-phase graph_invalid remediate graph-remediate],
    56 => %w[any-phase graph_invalid stopped stop-loud],
    57 => %w[any-phase transcript_ceiling paused pause-and-present],
    58 => %w[any-phase slow_stall_unattended paused pause-and-present],
    59 => %w[any-phase retry_cap_exhausted paused pause-and-present],
    60 => %w[any-work-phase budget_exhausted synthesis route-to-synthesis],
    61 => %w[any-finisher-phase budget_exhausted paused pause-and-present],
    62 => %w[any-work-phase phase_cap synthesis route-to-synthesis]
  }.freeze

  # The scanned census — the corpus's own citation count per file, generated
  # from the frozen scan rule at the repair (never hand-typed). Update it by
  # re-running the scan, never by editing a number to make a red go away.
  CITED = {
    "design/I04-agent-loop/DECISIONS.md" => [54],
    "design/I04-agent-loop/DESIGN.md" => [54, 54],
    "design/I06-quest-process/DESIGN.md" => [1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 4, 4, 5, 5, 5, 6, 6, 7, 7, 8, 8, 8,
                                            9, 9, 10, 10, 11, 11, 11, 12, 12, 12, 12, 12, 13, 13, 13, 13, 13, 13, 13,
                                            14, 14, 15, 15, 16, 16, 16, 17, 17, 17, 17, 17, 18, 18, 18, 18, 18, 18, 18,
                                            19, 19, 20, 20, 20, 21, 21, 22, 22, 22, 23, 23, 24, 24, 25, 25, 26, 26, 27,
                                            27, 28, 28, 29, 29, 30, 30, 31, 31, 32, 32, 33, 33, 34, 34, 35, 35, 36, 36,
                                            37, 37, 38, 38, 39, 39, 40, 40, 41, 41, 42, 42, 43, 43, 44, 44, 45, 45, 46,
                                            46, 46, 46, 47, 47, 47, 48, 48, 49, 49, 50, 50, 51, 51, 52, 52, 53, 53, 54,
                                            54, 54, 54, 54, 55, 55, 56, 56, 56, 56, 56, 57, 57, 57, 58, 58, 58, 59, 59,
                                            59, 60, 60, 60, 60, 61, 61, 61, 62, 62, 62, 62],
    "design/I07-assurance/DESIGN.md" => [45, 46, 47, 55, 55, 55, 55, 56, 56, 56, 56, 58, 61, 61],
    "design/I08-app-architecture/DESIGN.md" => [54, 54],
    "design/I08-app-architecture/artifacts/consumption-map.tsv" => [54]
  }.freeze

  # Every citation the scan finds: { file:, line:, form:, ordinal: }.
  def self.hits(root = REPO_ROOT)
    rows = []
    Dir.glob(GLOB.map { |g| File.join(root, g) }).sort.each do |path|
      rel = path.delete_prefix("#{root}/")
      File.read(path, encoding: "UTF-8").each_line.with_index(1) do |line, n|
        next if allowlisted?(rel, line)

        FORMS.each do |form, re|
          pos = 0
          while (m = re.match(line, pos))
            pos = m.end(0)
            next if (line[m.end(0)..] || "") =~ COUNT_TAIL

            m[1].scan(/(\d+)(?:\s*[\u2013-]\s*(\d+))?/).each do |a, b|
              (b ? (a.to_i..b.to_i) : [a.to_i]).each do |ord|
                rows << { file: rel, line: n, form: form, ordinal: ord } unless ord < 1
              end
            end
          end
        end
      end
    end
    rows
  end

  def self.allowlisted?(rel, line)
    ALLOW.any? { |a| a[:file] == rel && line.include?(a[:literal]) }
  end

  def live_rows
    @live_rows ||= conn[:phase_transitions].order(:ordinal).to_a.each_with_object({}) do |r, acc|
      acc[r[:ordinal].to_i] = [r[:from_phase], r[:event], r[:to_phase], r[:phase_kind_exit]].map(&:to_s)
    end
  end

  def conn
    @conn ||= Kquest::App["db.gateway"].connection
  end

  def tuple(row) = row.join("/")

  # 1. Every scanned citation names a pinned ordinal, and that ordinal is the
  #    live row. ALL mismatches are reported in one message, each naming the
  #    citation's file:line, the cited ordinal and both tuples, so the first
  #    failure is not the only one a maintainer sees.
  def test_every_cited_ordinal_names_the_pinned_live_row
    problems = self.class.hits.filter_map do |hit|
      pinned = PIN[hit[:ordinal]]
      live = live_rows[hit[:ordinal]]
      next if pinned && live == pinned

      "row-citation stale: #{hit[:file]}:#{hit[:line]} cites #{hit[:ordinal]} " \
        "(#{hit[:form]}) — pinned #{pinned ? tuple(pinned) : 'NO PINNED ROW'}, " \
        "live #{live ? tuple(live) : 'NO ROW'}"
    end
    assert problems.empty?,
           "the corpus cites #{problems.size} row(s) the live phase_transitions table no longer carries " \
           "(add/edit a row → re-check every prose ordinal): #{problems.join(' | ')}"
  end

  # 2. The scan's census is exactly the frozen one — file by file, with
  #    repetition. A hand-edited token, a newly landed citation and a deleted
  #    one are all loud here, at their own line.
  def test_the_cited_census_is_exactly_the_prose
    hits = self.class.hits
    scanned = hits.group_by { |h| h[:file] }
    scanned = scanned.transform_values { |hs| hs.map { |h| h[:ordinal] }.sort }
    problems = []
    (scanned.keys | CITED.keys).sort.each do |file|
      now = scanned[file] || []
      pinned = CITED[file] || []
      next if now == pinned

      (now.tally.keys | pinned.tally.keys).sort.each do |ord|
        cites = now.count(ord)
        pins = pinned.count(ord)
        next if cites == pins

        lines = hits.select { |h| h[:file] == file && h[:ordinal] == ord }.map { |h| h[:line] }.uniq
        where = lines.empty? ? "no line cites it" : "cited at #{lines.map { |n| ":#{n}" }.join(', ')}"
        problems << "#{file} — row #{ord}: the prose cites it #{cites}x, the census pins #{pins}x (#{where})"
      end
    end
    assert problems.empty?,
           "the corpus's row-citation census moved (re-scan and re-pin — never edit a count to make this " \
           "green): #{problems.join(' | ')}"
  end

  # 3. Every exemption is still earning its place: its literal is present
  #    exactly once in its file. A dead exemption fails; a new look-alike is
  #    scanned, not exempted.
  def test_the_allowlist_is_live
    problems = ALLOW.filter_map do |a|
      path = File.join(REPO_ROOT, a[:file])
      next "citation allowlist: #{a[:file]} is absent" unless File.exist?(path)

      found = File.read(path, encoding: "UTF-8").scan(a[:literal]).size
      next if found == 1

      "citation allowlist: #{a[:file]} carries #{a[:literal].inspect} #{found} times, wanted exactly 1 " \
        "(#{a[:why]})"
    end
    assert problems.empty?,
           "the citation allowlist no longer matches the corpus it exempts: #{problems.join(' | ')}"
  end
end

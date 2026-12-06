# frozen_string_literal: true

require_relative "../test_helper"

# I44 `row-citation-repair` — THE PINNED ROW-CITATION MAP.
#
# A transition row's ordinal is its file position (`config/db/seeds.rb`:
# `ordinal: i + 1` over `config/db/seeds/transitions.tsv`), never its
# identity: ONE insertion renumbers every row below it, and the design
# corpus's prose cites rows by ordinal. Nothing else reads those prose
# numbers — `check-transitions.sh` reads the seeds, the census tests read the
# TSVs — so before this file a renumbering drifted in silence. The rule this
# test exists to make loud:
#
#   ADD A ROW → RE-CHECK EVERY PROSE ORDINAL.
#
# It has three parts:
#   1. THE PIN (`PIN`): ordinal -> (from_phase, event, to_phase,
#      phase_kind_exit) for every ordinal the two design files cite, compared
#      against the LIVE `phase_transitions` table (never a copy of the TSV).
#   2. THE EXTRACTION (`cited_ordinals`): the frozen scan of the two files —
#      the `row`/`rows <list>` form, the backticked-parenthetical form, comma
#      lists expanded, en-dash ranges expanded inclusive, and ordinal-look-alike
#      counts ("rows 62 rules") dropped. The extracted set must equal `PIN`'s
#      keys EXACTLY, so a new citation cannot be added to the prose without a
#      pin, and a pin cannot be hand-curated smaller than the prose.
#   3. THE SITES (`SITES`): the enumerated citations of I04/I07/I08, whose
#      prose mixes ordinal-like numbers with transition ordinals, so those
#      three are pinned by anchor (the sentence) rather than by scanner: the
#      anchor must be present, the token after it must be the cited ordinal,
#      and the live row at that ordinal must be the row the sentence means.
#      A site fails naming its file, its anchor and the live tuple.
#
# I01/I02/I03/I05 carry no transition-ordinal citation today (measured at the
# repair); scanning I01 anyway keeps the next one from landing unpinned.
class RowCitationsTest < Minitest::Test
  FILES = [
    "design/I01-core-model/DESIGN.md",
    "design/I06-quest-process/DESIGN.md"
  ].freeze

  REPO_ROOT = File.expand_path("../..", __dir__)

  # The frozen extraction rule (see the class comment). A range `N-M` (en
  # dash) expands inclusively; ordinals are positive (`i + 1`), so a bare
  # `0` a sentence happens to carry is not a citation.
  ITEM = /\d+(?:\s*[\u2013-]\s*\d+)?/
  EXPR = /#{ITEM}(?:\s*,\s*#{ITEM})*/
  COUNT_TAIL = /\A\s+(rows|rules|lines|migrations|keys|stubs|records|sites)\b/

  def self.cited_ordinals(text)
    found = Hash.new { |h, k| h[k] = [] }
    text.each_line.with_index(1) do |line, n|
      [[/\brows?\s+\(?\s*(#{EXPR})/i, 1], [/`\s*\(\s*(#{EXPR})/, 1]].each do |re, group|
        pos = 0
        while (m = re.match(line, pos))
          pos = m.end(0)
          next if (line[m.end(0)..] || "") =~ COUNT_TAIL

          m[group].scan(/(\d+)(?:\s*[\u2013-]\s*(\d+))?/).each do |a, b|
            (b ? (a.to_i..b.to_i) : [a.to_i]).each { |ord| found[ord] << n unless ord < 1 }
          end
        end
      end
    end
    found
  end

  def self.read_cited
    FILES.each_with_object(Hash.new { |h, k| h[k] = [] }) do |file, acc|
      cited_ordinals(File.read(File.join(REPO_ROOT, file), encoding: "UTF-8")).each do |ord, lines|
        acc[ord].concat(lines.map { |n| "#{file}:#{n}" })
      end
    end
  end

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
    62 => %w[any-work-phase phase_cap synthesis route-to-synthesis],
  }.freeze

  I06 = "design/I06-quest-process/DESIGN.md"
  I04D = "design/I04-agent-loop/DESIGN.md"
  I04R = "design/I04-agent-loop/DECISIONS.md"
  I07 = "design/I07-assurance/DESIGN.md"
  I08 = "design/I08-app-architecture/DESIGN.md"

  # The nine citations outside I06's scanned set (the I43 insertion staled
  # them; the repair repaired them). They are ENUMERATED, not scanned, because
  # their prose mixes ordinal-like numbers with transition ordinals — a
  # generic scanner cannot tell "ordinal 50" from "§5 row 5" there, and a
  # scanner that guesses would either miss or invent. Each entry: the anchor
  # sentence (whitespace-normalized at run time), the token the prose must
  # carry, and the live row that token must name.
  SITES = [
    { file: I06, anchor: "`citation_coverage` (row", cited: "45",
      rows: { 45 => %w[synthesis phase_complete verification citation-coverage-exit] },
      why: "§2.1 step 5 — the synthesis hand-off on citation_coverage" },
    { file: I06, anchor: "`verification_clean → quest-done` (row", cited: "46",
      rows: { 46 => %w[verification phase_complete quest-done verification-terminal] },
      why: "§2.1 step 5 — verification_clean completes the quest" },
    { file: I06, anchor: "`verification_clean → quest-done` | report, depth | row", cited: "46",
      rows: { 46 => %w[verification phase_complete quest-done verification-terminal] },
      why: "§2.5 — the terminal row in the exits table" },
    { file: I06, anchor: "`any-phase graph_invalid → stopped` (", cited: "56",
      rows: { 56 => %w[any-phase graph_invalid stopped stop-loud] },
      why: "§2.5 — the one row that targets `stopped`" },
    { file: I04D, anchor: "pauses through its own transition row, at ordinal", cited: "54",
      rows: { 54 => %w[decompose budget_exhausted paused pause-and-present] },
      why: "§6.1 — the build's budget pause" },
    { file: I04R, anchor: "pauses through its own transition row at ordinal", cited: "54",
      rows: { 54 => %w[decompose budget_exhausted paused pause-and-present] },
      why: "DR-15 item 5 — the same row, stated in the record" },
    { file: I07, anchor: "`config/db/seeds/transitions.tsv` ordinals", cited: "55–56",
      rows: { 55 => %w[any-phase graph_invalid remediate graph-remediate],
              56 => %w[any-phase graph_invalid stopped stop-loud] },
      why: "§1 — the two graph_invalid rows a sweep reads" },
    { file: I07, anchor: "fires (ordinal **", cited: "55",
      rows: { 55 => %w[any-phase graph_invalid remediate graph-remediate] },
      why: "§4 — the zeros-red route to remediate" },
    { file: I07, anchor: "applies (ordinal **", cited: "56",
      rows: { 56 => %w[any-phase graph_invalid stopped stop-loud] },
      why: "§4 — the stop-loud fallback past the remediate cap" },
    { file: I07, anchor: "`any-finisher-phase / budget_exhausted` (ordinal **", cited: "61",
      rows: { 61 => %w[any-finisher-phase budget_exhausted paused pause-and-present] },
      why: "§4 — a finisher's budget crossing pauses" },
    { file: I08, anchor: "as their own row at ordinal", cited: "54",
      rows: { 54 => %w[decompose budget_exhausted paused pause-and-present] },
      why: "§2.8 — the build's own budget row" },
    { file: I08, anchor: "`decompose / budget_exhausted → paused` row at ordinal", cited: "54",
      rows: { 54 => %w[decompose budget_exhausted paused pause-and-present] },
      why: "§5 — the same row, in the superseded-claims table" }
  ].freeze

  def live_rows
    @live_rows ||= conn[:phase_transitions].order(:ordinal).to_a.each_with_object({}) do |r, acc|
      acc[r[:ordinal].to_i] = [r[:from_phase], r[:event], r[:to_phase], r[:phase_kind_exit]].map(&:to_s)
    end
  end

  def conn
    @conn ||= Kquest::App["db.gateway"].connection
  end

  def tuple(row) = row.join("/")

  # 1. The pin is exactly the set the prose cites — no hand-curation gap.
  def test_the_pin_is_exactly_the_set_the_two_design_files_cite
    cited = self.class.read_cited
    missing_from_pin = (cited.keys - PIN.keys).sort
    missing_from_prose = (PIN.keys - cited.keys).sort
    problems = []
    problems << "cited by the prose, absent from the pin: #{missing_from_pin.inspect}" unless missing_from_pin.empty?
    problems << "pinned, never cited by the prose: #{missing_from_prose.inspect}" unless missing_from_prose.empty?
    assert problems.empty?,
           "row-citation pin drift: the pin's #{PIN.size} ordinals are not the #{cited.size} " \
           "the prose cites (re-check every prose ordinal, then re-pin) — #{problems.join('; ')}"
  end

  # 2. Every pinned ordinal is the live row — the drift guard for any insertion
  #    or reroute. ALL mismatches are reported in one message, each naming the
  #    ordinal and the prose lines that cite it, so the first failure is not the
  #    only one a maintainer sees.
  def test_every_pinned_ordinal_is_the_live_row
    cited = self.class.read_cited
    problems = PIN.sort.filter_map do |ord, pinned|
      live = live_rows[ord]
      next if live == pinned
      where = (cited[ord] || []).uniq.join(", ")
      "row-citation drift: ordinal #{ord}#{where.empty? ? '' : " (#{where})"} — " \
        "pinned #{tuple(pinned)}, live #{live ? tuple(live) : 'NO ROW'}"
    end
    assert problems.empty?,
           "the pinned row-citation map no longer matches the live phase_transitions table — " \
           "#{problems.size} ordinal(s) moved under their prose citations: #{problems.join(' | ')}"
  end

  # 3. The enumerated sites: the sentence's token is the pinned ordinal and the
  #    live row at that ordinal is the row the sentence means.
  def test_every_enumerated_citation_names_the_row_its_sentence_means
    problems = SITES.filter_map do |site|
      text = File.read(File.join(REPO_ROOT, site[:file]), encoding: "UTF-8").gsub(/\s+/, " ")
      anchor = site[:anchor].gsub(/\s+/, " ")
      occurrences = text.scan(anchor).size
      next "row-citation stale: #{site[:file]} — anchor #{anchor.inspect} not found (0 occurrences)" if occurrences.zero?
      next "row-citation stale: #{site[:file]} — anchor #{anchor.inspect} is ambiguous (#{occurrences} occurrences)" if occurrences > 1

      rest = text[(text.index(anchor) + anchor.length)..] || ""
      token = rest[/\A\s*(\d+(?:\s*[\u2013-]\s*\d+)?)/, 1]
      site_problems = []
      unless token&.strip == site[:cited]
        site_problems << "cited #{token&.strip.inspect}, pinned #{site[:cited].inspect}"
      end
      site[:rows].each do |ord, row|
        live = live_rows[ord]
        site_problems << "ordinal #{ord}: pinned #{tuple(row)}, live #{live ? tuple(live) : 'NO ROW'}" if live != row
      end
      next if site_problems.empty?

      "row-citation stale: #{site[:file]} — #{site[:why]} (anchor #{anchor.inspect}): #{site_problems.join('; ')}"
    end
    assert problems.empty?,
           "the enumerated citation map no longer names the rows its sentences mean: #{problems.join(' | ')}"
  end
end

# frozen_string_literal: true

require_relative "../support/tool_rig"

# The fixture-texts loader's own tests (I14 Part 2 / AC2): the census, the
# canonical calls, the substitution law's loud failure, and spot byte-matches.
#
# The §3.9 success-notes pin is gone with the corpus: the design document is
# archived under design-archive/v2/, so the comparison has no counterpart and
# comparing a constant against itself asserts nothing. The loader's byte-pins
# on lib/kquest/tools/fixtures/ remain.
class TextsTest < Minitest::Test
  include ToolRig

  def test_loader_census_31_tools_122_refusal_sections
    # 28 → 31 (I50 `proposal-unit`): `propose` (9 classes), `dispose` (7) and
    # `edit` (5) arrive with their fixture files, and frontier_add gains ONE
    # (`addition-is-a-proposal`). 100 + 9 + 7 + 5 + 1 = 122.
    # I64 section-review re-aim: 31 → 32 — the arc's one tool joins.
    assert_equal 32, Kquest::Tools::Texts.tool_names.size
    # 26 → 27 / 77 → 80 (I05 DR-16, the map made readable): the 27th tool
    # frontier_list — one NEW section (filed-invalid; its cursor refusal is
    # list's frozen line, borrowed — no second copy) and two NEW sections on
    # frontier_add (unknown-chapter, chapter-retired — byte-identical to
    # frontier_file's two; the one-call pose-and-file form). 77 + 1 + 2 = 80.
    # 76 → 77 (I05 DR-14, the stage-2 live observation on quest 58020251):
    # one NEW section on report_draft — version-not-draft, the nil-draft
    # crash taught at the tool (the v1 label parsed, an explicit version
    # never created). 76 + 1 = 77.
    # 73 → 76 (quest restructure stage 2, I21 `explore-survey`): three NEW
    # sections on frontier_close — the filed note's law (closure-note-
    # required, closure-note-forbidden, closure-type-unknown; I05 DR-13).
    # 73 + 3 = 76.
    # 59 → 65 (quest restructure stage 2, I19 `settle`): the 26th tool
    # frontier_file — six NEW sections (unknown-node, the eighth byte-
    # identical copy of the ONE node-address law; reason-empty; entry-
    # closed; unknown-chapter; chapter-retired; already-beside). 59 + 6 = 65.
    # 65 → 73 (quest restructure stage 2, I20 `corroborate`): eight NEW
    # sections on two existing tools — evidence_add (independence-unknown,
    # independence-of-required, independence-of-forbidden, independence-of-
    # self, relation-unknown) and edge_add (kind-unknown, lines-required,
    # restatement-one-parent). 65 + 8 = 73.
    # 57 → 59 (I15 never-raw): two NEW refusal sections — tool-failure
    # (harness, the I15 never-raw backstop — BACKLOG H0) and empty-fetch
    # (web_fetch — BACKLOG H9). PLUS the one NEW `### answer:` segment
    # (source_grep zero-matches — the RULED-IN explicit zero-match answer),
    # a new section KIND that the census counts separately, never as a
    # refusal. 57 + 2 = 59.
    # 52 → 57 (I14 addressing-hygiene): five NEW sections — invalid-cursor
    # (list, the ONE cursor law; search/source_list borrow it, no second
    # copy), types-invalid (neighbors), evidence-id (node_get),
    # unknown-node (frontier_close — the SEVENTH byte-identical copy; its
    # raise site had no frozen section), quest-param-refused (retrieve);
    # source_read's window-beyond-eof → mismatched-chunk-owner is the ONE
    # declared rename (count-neutral). 52 + 5 = 57.
    # 51 → 52: the 2026-11-30 claim-text byte cap (the live 2026-11-29
    # passage-length claim blew PG::ProgramLimitExceeded on
    # uq_claims_quest_canonical — index row 2752 > btree v4 max 2704);
    # claim_add gains text-too-long (borrowed by claim_set and the
    # evidence_add fused leg — the terminal-shape borrow precedent).
    # 50 → 51: the 2026-11-29 retrieval shakedown gave source_grep real Ruby
    # regex semantics (the RE in grep is regular expression — the live
    # agent's alternations silently returned empty under the escape-law) and
    # pattern-invalid teaches the unusable-pattern domain (invalid syntax,
    # catastrophic backtracking past the per-chunk time bound).
    # 50 → 49 → 50: the 2026-11-29 shakedown stop-loud added edge_add's
    # dual-arm refusal (the write-time mirror of claim_set's — a
    # derives_from edge onto a terminal-bearing claim must refuse, not
    # reach the boundary).
    # 49's arithmetic: the byte-citation flip (ENTRY 2) nets ZERO.
    # evidence_add loses the three retired verbatim-span classes
    # (unanchored-span, span-beyond-snapshot, span-offset-mismatch) and
    # gains unread-range + invalid-range (−3 +2); duplicate-span →
    # duplicate-range (a successor, count-neutral); source_read loses
    # offset-beyond-eof and gains the renamed mismatched-chunk-owner
    # (a successor,
    # count-neutral) + unchunked-source (+1); non-sliced-read/
    # pattern-required re-taught (count-neutral); the other 25 tools
    # unchanged. 49 − 3 + 2 + 1 = 49, +1 dual-arm = 50.
    # 85 → 98 (I48 `question-tree`): the tree's own refusals — frontier_add
    # gains no-anchor, unknown-question, parent-closed, expansion-unknown,
    # expansion-reason-required and parent-and-chapter (+6); frontier_close
    # anchor-required, unknown-question and no-open-question (+3);
    # frontier_file anchor-required, unknown-question and descent-not-filable
    # (+3); frontier_list question-mode and unknown-question (+2). No section
    # is removed: every landed refusal keeps its byte copy. 85 + 14 = 99.
    # 99 → 100 (I49 `contracted-outline`, closing I48's F-1): frontier_add
    # gains expansion-without-parent (+1) — a stance named with no parent is
    # refused and taught instead of being silently dropped at the insert.
    # 99 + 1 = 100.
    # 100 → 122 (I50 `proposal-unit`), then 122 → 126 (I51 `briefing-pen`): the
    # pen's widened verbs each freeze the class their new refusal teaches —
    # dispose `not-active` + `not-retired` (retire/restore), edit
    # `position-unknown` (move_to), propose `actor-unknown` (the actor argument) —
    # 122 + 4 = 126. `not-proposed`'s line GREW (both lifecycles taught) and its
    # class is unchanged, so the count moves by the four NEW sections only.
    # 126 → 127 (I56 `stop-dial-conformance`): report_bind gains
    # `finish-requires-bound-version` (§S5.1) — the in-turn finish refusal's
    # frozen line, rendered only through Texts.refusal.
    # 127 → 128 (I58 `pen-turn-and-fold`, ENTRY 2): harness.md gains
    # `turn-guard` — the operator's turn gate in the one funnel
    # (`OperatorWrite.write!` refuses off-turn), class TURN-GUARD.
    # 128 → 127 (I60 `first-try-tools`, R3): TWO leave — edge_add's
    # `lines-required` (unreachable: the first-parent edge is accepted, D2)
    # and frontier_close's `closure-note-forbidden` (ruling (a): a mechanism
    # closure may carry its optional note, D7); ONE joins — web_fetch's
    # `url-not-served` (the served gate, D11); ONE is RENAMED — evidence_add's
    # `independence-of-self` → `independence-of-invalid` (R3: ONE class over
    # three located defects). Refusal texts 128 → 127; migrations 43 → 45.
    # 127 → 132 (I61 `section-drafts`): FIVE join — report_draft's
    # `empty-draft`; report_bind's `nothing-to-bind`, `version-standing` and
    # `phase-not-synthesis`; evidence_add's `container-not-evidence` — and
    # NONE leave (the `## <key>` grammar's three named lines die with their
    # file's rewrite, inside these same files' re-aims). A LITERAL on the
    # fixtures by design — every future refusal moves this line.
    # I62 `attach-saved-sources` (R2): web_fetch's `url-not-served` text is
    # RE-WORDED in place (E28: two slots, three arms) — COUNT-NEUTRAL; 132
    # stands.
    # 132 → 140 (I63 `wire-error-arm`, E33): EIGHT join — FOUR on each wire
    # door's fixture (web_search.md and web_fetch.md): provider-rate-limited,
    # provider-credential-rejected, provider-request-refused, provider-failed
    # (R2 — distinct teachings, distinct classes; the audit census is the
    # operator's instrument) — and NONE leave.
    # I64 section-review re-aim: 140 → 152 (eleven classes join
    # section_review.md, one joins report_draft.md — the census asserts the
    # shape by what joins, never a frozen total).
    # I65 ladder-assembly §G6 re-aim: 152 → 157 (FIVE join: the level arm's
    # four in section_review.md + NOTHING-ACCEPTED in report_bind.md —
    # AC3's shape, read by what joins).
    # I66 continuous-acceptance §G6 re-aim: 157 → 158 — ONE joins: the
    # SECTION-DRAFT-REQUIRED line in report_draft.md (§G4 R5; §S1's frozen
    # text — the census asserts the shape by what joins, never a total).
    assert_equal 158, Kquest::Tools::Texts.tool_names
                          .sum { |n| Kquest::Tools::Texts.refusal_classes(n).size }
  end

  def test_every_tool_carries_a_canonical_call
    Kquest::Tools::Texts.tool_names.each do |name|
      refute_empty Kquest::Tools::Texts.canonical_calls(name), "fixtures/#{name}.md"
    end
  end

  def test_unknown_refusal_class_raises_loudly
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("claim_add", "no-such-class") }
    assert_raises(StandardError) { Kquest::Tools::Texts.refusal("no_such_tool", "unknown-node") }
  end

  def test_missing_slot_raises_loudly
    assert_raises(KeyError) { Kquest::Tools::Texts.refusal("edge_add", "unknown-node") }
  end

  def test_byte_match_spot_checks
    # Token-form checks (I07 template law): the frozen line carries %{key}
    # tokens; the render replaces exactly those tokens — every spot check
    # names a TOKEN, never a regex over prose.
    line = frozen_refusal("edge_add", "unknown-node")
    assert_includes line, "%{id}"
    assert_equal line.gsub("%{id}") { "K9" },
                 Kquest::Tools::Texts.refusal("edge_add", "unknown-node", id: "K9")

    line = frozen_refusal("web_fetch", "duplicate-fetch")
    assert_includes line, "%{src}"
    assert_includes line, "%{title}"
    assert_equal line.gsub("%{src}") { "C1" }.gsub("%{title}") { "A page" },
                 Kquest::Tools::Texts.refusal("web_fetch", "duplicate-fetch",
                                              src: "C1", title: "A page")

    # I23 (I05 DR-15): the line gained the %{section} token — the spot
    # check names every token the frozen line carries.
    line = frozen_refusal("report_bind", "ordinal-unbound")
    assert_includes line, "%{section}"
    assert_equal line.gsub("%{ordinal}") { "[^3]" }
                     .gsub("%{section}") { 'in section "ch1"' }
                     .gsub("%{corpus}") { "holds 2 sources (ordinals 1..2" }
                     .gsub("%{imports}") { "holds 1 more" },
                 Kquest::Tools::Texts.refusal("report_bind", "ordinal-unbound",
                                              ordinal: "[^3]", section: 'in section "ch1"',
                                              corpus: "holds 2 sources (ordinals 1..2",
                                              imports: "holds 1 more")

    # R11 (I61, ruled in seat): the VERSION-STANDING template lost its
    # leading word — the slot alone carries the shared `"version <n>"`
    # convention (VERSION-FROZEN and VERSION-NOT-DRAFT use it), so the
    # render reads "version 1 is standing", never "version version 1".
    line = frozen_refusal("report_bind", "version-standing")
    assert_includes line, "%{version}"
    refute_includes line, "version %{version} is standing",
                   "the duplicated word is gone (the slot names the version)"
    assert_equal line.gsub("%{version}") { "version 1" },
                 Kquest::Tools::Texts.refusal("report_bind", "version-standing",
                                              version: "version 1")
  end

  # The template law's mechanical sweep (I07): EVERY refusal class renders
  # with a synthetic hash of exactly its own tokens — the render raises
  # nothing, leaves no %{ residue, and no frozen line carries a % outside a
  # well-formed %{token} reference (a stray % would break the format render).
  def test_every_refusal_class_renders_with_synthetic_slots
    Kquest::Tools::Texts.tool_names.each do |tool|
      Kquest::Tools::Texts.refusal_classes(tool).each do |class_id|
        line = Kquest::Tools::Texts.frozen_refusal(tool, class_id)
        tokens = line.scan(/%\{([a-z_0-9]+)\}/).flatten.map(&:to_sym).uniq
        synthetic = tokens.to_h { |key| [key, "x-#{key}-x"] }
        rendered = Kquest::Tools::Texts.refusal(tool, class_id, **synthetic)
        refute_includes rendered, "%{",
                        "#{tool}:#{class_id} rendered with %{ residue — a token failed to hit"
        tokens.each do |key|
          assert_includes rendered, "x-#{key}-x",
                          "#{tool}:#{class_id} token #{key} did not render"
        end
        residual = line.gsub(/%\{[a-z_0-9]+\}/, "")
        refute_includes residual, "%",
                        "#{tool}:#{class_id} carries a literal % outside a %{token} reference"
      end
    end
  end

  def test_harness_fixture_carries_the_five_landed_texts
    assert_equal %w[tool-deadline tool-failure turn-guard unknown-tool write-guard], Kquest::Tools::Texts.refusal_classes("harness").sort
  end

  def test_error_class_is_the_census_token
    assert_equal "DUPLICATE-LABEL", Kquest::Tools::Texts.error_class("claim_add", "duplicate-label")
    assert_equal "NON-SLICED-READ", Kquest::Tools::Texts.error_class("source_read", "non-sliced-read")
    assert_equal "MODEL-NAME-REFUSED", Kquest::Tools::Texts.error_class("retrieve", "model-name-refused")
  end
end

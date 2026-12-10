# frozen_string_literal: true

require_relative "../test_helper"

# I23 `citation-index` (I02 DR-19) — the synthesis task text says the
# citation convention the binder implements. The old row said "local
# ordinals"; two fresh quests' syntheses read that as per-section counts and
# evidence aliases while the binder resolves [^n] as the n-th source of the
# quest's citation index (I02 §9 steps 1 and 4 — DR-12 already rejected
# per-SECTION ordinals as its alternative (c)). The prompt is a versioned
# instrument (truth quest K69): the row's text AND its provenance are pinned
# here; the standing config-rows test (the provenance cites I06 §9) stays
# green untouched.
class SynthesisTaskTextTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    # The rows are SEED DATA; other suites' sweeps empty the config tables.
    # Re-load the seeds file so the constant and the row mirror it (the
    # ConfigRowsTest pattern).
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
    _, @text, @provenance = PHASE_TASK_TEXTS.fetch("phase_task_text.synthesis")
    @row = conn[:tool_config].where(key: "phase_task_text.synthesis").first
  end

  def test_the_row_is_the_text_value_triple
    num, = PHASE_TASK_TEXTS.fetch("phase_task_text.synthesis")
    assert_nil num, "a text carrier, never a number"
    refute_nil @row
    assert_equal @text, @row.fetch(:text_value), "the seeded row mirrors the seeds file"
    assert_equal @provenance, @row.fetch(:provenance)
  end

  def test_the_text_names_the_convention_the_binder_implements
    assert_includes @text, "Write the report FROM THE GRAPH", "the opening is byte-identical"
    assert_includes @text, "cited with the quest's corpus ordinals [^n]"
    assert_includes @text, "n is the source's C<n> staging ordinal exactly as source_list lists it"
    assert_includes @text, "the source_list order IS the citation index: one quest-wide table"
    assert_includes @text, "never a per-section count and never an evidence E<n>"
    assert_includes @text, "imports explicitly marked, never silent, R-026/R-027).", "the closing clause is byte-identical"
    # I61 `section-drafts` (R10b): the per-section clause rides AFTER the
    # citation-convention clause and BEFORE the finish condition.
    assert_includes @text,
                    "The report is written PER SECTION of the outline (a section is a " \
                    "surviving question — BRIEF §6 L21/L22): report_draft section:\"<the " \
                    "outline's dotted address>\" deliverable:<the prose that binds> " \
                    "working:<the working container — notes and reasoning, kept as " \
                    "provenance, never bound; it cannot mint claims>; the SECTIONS block " \
                    "below lists every address and its state; a revise omits the region it keeps. "
    clause_at = @text.index("The report is written PER SECTION")
    finish_at = @text.index("FINISH CONDITION:")
    refute_nil clause_at
    refute_nil finish_at
    assert_operator clause_at, :<, finish_at, "the clause rides before the finish condition"
  end

  # I56 §S5.2: the finish condition is TAUGHT FIRST (the depth-synthesis
  # finding — the correct refusal used to land only after the attempt could
  # no longer be saved). Every earlier clause is byte-identical.
  def test_the_text_carries_the_finish_condition
    # I66 continuous-acceptance §G6 re-aim (R8): the finish condition is now
    # the UNSCOPED round's — the clause names the ACCEPTED set as what binds
    # and forbids drafting to fill; the bytes are the amended instrument's.
    assert_includes @text,
                    "UNSCOPED ROUND (no section block) — FINISH CONDITION: this phase ENDS only " \
                    "with a STANDING BOUND version — report_bind binds the ACCEPTED set (the " \
                    "sections accepted in their own rounds; a drafted section binds never), " \
                    "and only then end with your summary; do not draft here to fill — a " \
                    "section whose questions are still open is the labelled frontier; a " \
                    "text-only ending before a version is bound is refused in-turn.",
                    "the finish sentence rides after the closing clause"
  end

  def test_the_ambiguous_phrase_is_gone_from_the_text
    refute_includes @text, "local ordinals",
                    "the phrase two fresh quests' syntheses read as per-section counts"
  end

  def test_the_provenance_logs_the_instrument_change
    assert_includes @provenance, "I06 §9.4", "the design § the row was transcribed from (the standing pin)"
    assert_includes @provenance, "I02 DR-11"
    assert_includes @provenance, "amended 2026-12-04 (I02 DR-19, a logged instrument change"
    assert_includes @provenance, "truth quest K69"
    assert_includes @provenance, "source_list"
    # I56 §S5.2: the amendment is APPENDED — the landed provenance stays.
    assert_includes @provenance, "amended 2026-12-08 by I56 stop-dial-conformance, a logged instrument change"
    assert_includes @provenance, "BRIEF §6 L10, §6 L14"
    assert_includes @provenance, "finding-20261207T1016Z-depth-synthesis-died-without-a-bound-report.md"
    # I61 `section-drafts` (R10b): the amendment is APPENDED after the I56
    # amendment's closing words — never inserted inside a citation.
    assert_includes @provenance,
                    "amended 2026-12-09 by I61 section-drafts, a logged instrument change " \
                    "(BRIEF §6 L21, L22, L25; θ note §2.7, §7.7): the report is drafted per " \
                    "section of the outline with the two regions L25 names — the free-form " \
                    "“## <key>” whole-report draft is gone; every other clause is byte-identical"
    assert_includes @provenance, "every other clause is byte-identical"
  end

  def test_no_other_task_text_row_carries_the_ambiguous_phrase
    PHASE_TASK_TEXTS.each do |key, (_, text, provenance)|
      next if key == "phase_task_text.synthesis"

      refute_includes text.to_s, "local ordinals", "#{key}'s TEXT still says 'local ordinals'"
      refute_includes provenance.to_s, "local ordinals", "#{key}'s provenance still says 'local ordinals'"
    end
  end
end

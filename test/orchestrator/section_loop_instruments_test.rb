# frozen_string_literal: true

# I66 continuous-acceptance — THE INSTRUMENTS AND THE FROZEN LINE (gate
# `loop-instruments`; rulings R5, R8). The builder adds the raw-class sweep
# through the harness for the ONE new class.
require_relative "../test_helper"
require "digest"
require_relative "../../lib/kquest/orchestrator/phase_runner"

class SectionLoopInstrumentsTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection
  def text(key) = conn[:tool_config].where(key: key).get(:text_value)
  def prov(key) = conn[:tool_config].where(key: key).get(:provenance)
  def repo_root = File.expand_path("../..", __dir__)

  def test_the_synthesis_instrument_names_the_section_round_and_the_accepted_set
    s = text("phase_task_text.synthesis")
    assert_includes s, "SECTION ROUND when the prompt carries a SECTION TO DRAFT or SECTION TO REVISE block: this round writes or revises exactly THAT section"
    assert_includes s, "never report_bind here (the accepted set binds at the quest's terminus)"
    assert_includes s, "UNSCOPED ROUND (no section block) — FINISH CONDITION: this phase ENDS only with a STANDING BOUND version — report_bind binds the ACCEPTED set"
    assert_includes s, "do not draft here to fill — a section whose questions are still open is the labelled frontier"
    assert_includes prov("phase_task_text.synthesis"), "amended 2026-12-10 by I66 continuous-acceptance, a logged instrument change"
  end

  def test_the_verification_instrument_s_ordering_sentence
    v = text("phase_task_text.verification")
    assert_includes v, "the levels assemble at the quest's terminus — sections are accepted in the build, at band boundaries, in their own rounds, never mid-build"
    assert_includes prov("phase_task_text.verification"), "amended 2026-12-10 by I66 continuous-acceptance"
    assert_includes v, "SECTION REVIEW when the prompt carries a SECTION UNDER REVIEW block", "I64's clauses byte-kept"
  end

  # I66-R19 — the BYTE-EXACT pin for BOTH instruments (AC11 / §S1): the LIVE
  # text is the base text with exactly the ONE amended sentence replaced, and
  # the LIVE provenance is the base provenance + the frozen gain (the frozen
  # verb is GAINS — the delivered reference stuttered the phrase "the
  # model-judged audit sentence" into the verification provenance; the pin
  # was RED on that stutter before the one-line fix in config/db/seeds.rb).
  # The base bytes were taken ONCE from `git show fba18b9:config/db/seeds.rb`
  # and are frozen here as sha256 hex literals; the two gains and the two
  # sentences are cut from the frozen record's §S1 BY SCRIPT — never re-typed
  # (build/I66-continuous-acceptance-table/probes/repair/
  # ac11_pin_extraction.py, its log beside it). The suffix removal and the
  # substitution must each hit exactly once — never a no-op.
  SYNTH_NEW = "SECTION ROUND when the prompt carries a SECTION TO DRAFT or SECTION TO REVISE block: this round writes or revises exactly THAT section (report_draft section:\"<its address>\" deliverable:… working:…) and ends with a short summary — the round's artifact is that section's draft; never report_bind here (the accepted set binds at the quest's terminus). UNSCOPED ROUND (no section block) — FINISH CONDITION: this phase ENDS only with a STANDING BOUND version — report_bind binds the ACCEPTED set (the sections accepted in their own rounds; a drafted section binds never), and only then end with your summary; do not draft here to fill — a section whose questions are still open is the labelled frontier; a text-only ending before a version is bound is refused in-turn."
  SYNTH_OLD = "FINISH CONDITION: this phase ENDS only with a STANDING BOUND version — report_draft each section, then report_bind, and only then end with your summary; a text-only ending before a version is bound is refused in-turn."
  SYNTH_GAIN = "; amended 2026-12-10 by I66 continuous-acceptance, a logged instrument change (BRIEF §6 L10, L14, L24; θ note §2.7 — continuous acceptance: build question → accept section → next question): the section round is named (a round with a section block writes THAT section and ends with a summary — its artifact is the draft); the FINISH CONDITION is the UNSCOPED round's and names the accepted set as what binds; every other clause is byte-identical"
  VERIF_NEW = "block: the levels assemble at the quest's terminus — sections are accepted in the build, at band boundaries, in their own rounds, never mid-build; this round judges the level"
  VERIF_OLD = "block: this round judges the level"
  VERIF_GAIN = "; amended 2026-12-10 by I66 continuous-acceptance, a logged instrument change (BRIEF §6 L10, L12; θ note §2.7): the levels' ordering sentence — sections are accepted in the build at band boundaries, the levels assemble at the terminus; every other clause is byte-identical"
  BASE_SYNTH_TEXT_SHA256 = "62b4d20559edaee44f34aa857aa3981d961f422433a506cf5d0570c7b182c17c"
  BASE_SYNTH_PROV_SHA256 = "eabbe9fcd5b3786949d6287d9e7eed1cfbfdfe26b3cce2ed9bc3f50e212b8443"
  BASE_VERIF_TEXT_SHA256 = "0ecfe201aacff24973c8ed3377bbc45862c4067243c3680db8dfad95ec66e44a"
  BASE_VERIF_PROV_SHA256 = "68e111f2c63cdd1e69432193ebd9726fe76a99a6a44ce32ca2c91fa1d51e7ccc"

  def test_the_instruments_are_byte_exact_the_base_plus_the_frozen_gain
    s = text("phase_task_text.synthesis")
    v = text("phase_task_text.verification")
    ps = prov("phase_task_text.synthesis")
    pv = prov("phase_task_text.verification")
    # exactly once — never a no-op: each substituted sentence occurs once, and
    # each provenance ENDS with its gain exactly once before it is removed.
    assert_equal 1, s.scan(SYNTH_NEW).size, "the amended synthesis sentence present exactly once"
    assert_equal 1, v.scan(VERIF_NEW).size, "the amended verification sentence present exactly once"
    assert_equal 1, ps.scan(SYNTH_GAIN).size, "the synthesis gain appended exactly once"
    assert_equal 1, pv.scan(VERIF_GAIN).size, "the verification gain appended exactly once"
    assert ps.end_with?(SYNTH_GAIN), "the synthesis provenance GAINS at its end"
    assert pv.end_with?(VERIF_GAIN), "the verification provenance GAINS at its end"
    assert_equal BASE_SYNTH_TEXT_SHA256, Digest::SHA256.hexdigest(s.sub(SYNTH_NEW, SYNTH_OLD)),
                 "synthesis text == the base text with exactly the amended sentence replaced"
    assert_equal BASE_VERIF_TEXT_SHA256, Digest::SHA256.hexdigest(v.sub(VERIF_NEW, VERIF_OLD)),
                 "verification text == the base text with exactly the amended sentence replaced"
    assert_equal BASE_SYNTH_PROV_SHA256, Digest::SHA256.hexdigest(ps.delete_suffix(SYNTH_GAIN)),
                 "synthesis provenance == the base provenance + the frozen gain"
    assert_equal BASE_VERIF_PROV_SHA256, Digest::SHA256.hexdigest(pv.delete_suffix(VERIF_GAIN)),
                 "verification provenance == the base provenance + the frozen gain (the stutter's RED)"
  end

  def test_the_one_new_frozen_line_and_the_census_shape
    fx = File.read(File.join(repo_root, "lib/kquest/tools/fixtures/report_draft.md"))
    assert_equal 1, fx.scan(/^### refusal: section-draft-required$/).size
    assert_includes fx, "REFUSAL: SECTION-DRAFT-REQUIRED: this round drafts section %{section} \"%{title}\" and it carries no deliverable yet"
    assert_includes Kquest::Tools::Texts.refusal("report_draft", "section-draft-required", section: "1.1", title: "T"),
                    'REFUSAL: SECTION-DRAFT-REQUIRED: this round drafts section 1.1 "T"'
    refute_includes File.read(File.join(repo_root, "lib/kquest/tools/fixtures/report_bind.md")),
                    "SECTION-DRAFT-REQUIRED", "the class lives ONCE, in its own fixture"
    assert_equal 19, conn[:stop_rules].count, "no new stop rule"
    assert_equal 108, conn[:phase_transitions].count, "the table's count rides the census gate's shape"
    # AC11: no new phase kind — the CHECK's vocabulary is the landed 11.
    kinds = conn.fetch("SELECT pg_get_constraintdef(oid) AS def FROM pg_constraint " \
                       "WHERE conname = 'ck_phases_kind' AND conrelid = 'phases'::regclass").first.fetch(:def)
    assert_equal 11, kinds.scan(/'([a-z0-9-]+)'::text/).flatten.size, "no new phase kind (11)"
  end

  # I66-R16(c) — the ruling's boundary, pinned: the loop's verdict tool JOINS
  # the phase surface (P8's repair); Ladder's own surface does NOT move.
  def test_the_surface_boundary_the_verdict_tool_joins_the_phase_surface_only
    assert_includes Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE, "section_review",
                    "I66-R16: the phase surface offers the verdict tool"
    assert_includes Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE, "report_draft",
                    "the write tool stays offered"
    refute_includes Kquest::Orchestrator::Ladder::OPERATOR_SURFACE, "section_review",
                    "I66-R16's boundary: the Ladder surface is NOT touched"
    assert_equal %w[claim_add evidence_add claim_set node_get edge_add frontier_add frontier_close
                    propose status search list paths mass neighbors source_read source_grep
                    source_list web_search web_fetch retrieve report_draft report_bind
                    quest_status],
                 Kquest::Orchestrator::Ladder::OPERATOR_SURFACE,
                 "the Ladder surface stays byte-identical to the base"
  end

  Minitest.after_run { puts "SECTION_LOOP_INSTRUMENTS_OK" }
end

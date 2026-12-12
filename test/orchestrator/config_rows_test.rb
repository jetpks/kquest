# frozen_string_literal: true

require_relative "../test_helper"

# The I15 config rows (Part 12): the five phase-kind task texts (the phase
# prompt's first part, transcribed from the I06 §9 Task lines with their §
# provenance), `verification.spot_check_n` (I07 DR-02 ruling A) and
# `assurance.poll_interval_s` (I08 §3.4 default) — asserted BY NAME from the
# live seeded rows (the I14 dedup-constants pattern).
class ConfigRowsTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  def setup
    # The rows are SEED DATA; other suites' cleanup sweeps empty the config
    # tables (the standing law). The seeds' delete+insert shape is idempotent
    # — re-run the seed load here so the rows always mirror the seeds file
    # (the constants are removed first so the reload is silent).
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def rows
    @rows ||= conn[:tool_config].to_h { |r| [r.fetch(:key), r] }
  end

  def test_phase_task_text_rows_exist_for_all_five_kinds_with_provenance
    %w[decompose frontier-build descent synthesis verification].each do |kind|
      key = "phase_task_text.#{kind}"
      row = rows[key]
      refute_nil row, "the #{key} row exists (the phase prompt's first part)"
      assert_match(/\S/, row.fetch(:text_value).to_s, "the #{key} row carries its task text")
      assert_includes row.fetch(:provenance), "I06 §9",
                      "the provenance cites the design § the text was transcribed from"
    end
  end

  # Amended 2026-11-28 (the shakedown): the frozen I06 §9.1 line commanded
  # anchoring to a corpus that is empty by design — the amended text teaches
  # the loop (agenda direction → fetch citable → anchor to the fetched).
  def test_decompose_task_text_teaches_the_corpus_building_loop
    text = rows.fetch("phase_task_text.decompose")[:text_value]
    assert_includes text, "The citable corpus starts EMPTY: you build it"
    assert_includes text,
                    "cite byte-range evidence and claim nodes",
                    "the byte-citation flip: the anchor is the served byte range"
    assert_includes text, "citable NOW — cite them directly",
                    "the R-003 amendment's clause: already-staged sources need no " \
                    "re-fetch — the residual framing made agents hesitate to anchor " \
                    "what they hadn't fetched this phase"
    assert_includes text, "THIS phase: work up to %{fan_out} direction(s)",
                    "the bounded-goal law (2026-11-28): each phase is ONE context " \
                    "window — the genesis framing, lost in migration; since I47 the " \
                    "bounded directions are the resolved band's fan-out CEILING"
  end

  # I51 `briefing-pen` (§S2.3; BRIEF §6 L10 — the prompt is the codebook): the
  # seeded briefing text said "the session ends at the operator's sign-off",
  # which is FALSE once Finalize is the terminus. The instrument is amended in
  # the same iteration that changes the law, and the row's provenance says so.
  def test_briefing_task_text_names_finalize_and_no_longer_names_the_signoff
    row = rows.fetch("phase_task_text.briefing")
    text = row.fetch(:text_value).to_s

    assert_includes text, "FINALIZE", "the terminus is named for the agent to read"
    refute_includes text.downcase, "sign-off",
                    "the sign-off is no longer the end of the session's authority"
    assert_includes text, "ACCEPTED chapter is scope and a STAGED one is not"
    assert_includes text, "closing the session WITHOUT finalizing leaves the quest in briefing"
    assert_includes row.fetch(:provenance), "I51 `briefing-pen`",
                    "a seeded instrument edit is a logged change"
  end

  def test_descent_task_text_is_transcribed_from_i06_s9_3
    assert_includes rows.fetch("phase_task_text.descent")[:text_value],
                    "resolve its descent need"
  end

  def test_verification_spot_check_n_is_twenty_per_the_dr02_ruling
    row = rows.fetch("verification.spot_check_n")
    assert_equal 20, row.fetch(:num_value).to_i, "I07 DR-02 ruling A: fixed n = 20"
    assert_includes row.fetch(:provenance), "I07 DR-02 ruling A"
  end

  def test_assurance_poll_interval_is_thirty_seconds_per_i08_s3_4
    row = rows.fetch("assurance.poll_interval_s")
    assert_equal 30, row.fetch(:num_value).to_i, "I08 §3.4 default"
    assert_includes row.fetch(:provenance), "I08 §3.4"
  end

  # The prompt-text abstraction pin (the domain split's no-migration law):
  # prompt text stays abstract of the tool surface — tool names are taught
  # by the registry, never by the prompt — so a registry change reaches the
  # quest's NEXT session with NO DB prompt-text migration. The pin covers
  # the census's three write-tool names (Texts.tool_names.first(3)): they
  # appear in no PHASE_TASK_TEXTS value. The rest of the census list is not
  # pinnable by substring and is out of this pin's law anyway: the
  # corpus-building loop deliberately teaches the web wire pair
  # (web_search/web_fetch, I06 §9.1/§9.2), and plain English words collide
  # with tool names (descent's "search and fetch").
  def test_prompt_texts_stay_abstract_of_the_tool_surface
    write_tools = Kquest::Tools::Texts.tool_names.first(3)
    assert_equal %w[claim_add evidence_add claim_set], write_tools
    PHASE_TASK_TEXTS.each do |key, (_, text, _)|
      write_tools.each do |name|
        refute_includes text.to_s, name,
                        "#{key} names #{name} — prompt text teaches verbs, the registry teaches names"
      end
    end
  end

  def test_no_engine_config_change_and_no_seeded_provider_rows
    assert_equal 18, conn[:engine_config].count,
                 "the I13 engine config seeds + the 2026-11-28 transport_drain_s law " \
                 "(Part 13 frozen at 15; the drain window, the 2026-11-29 FM-27 " \
                 "tool_leak_teach_cap, and I11's engine.inference_busy_backoff_cap_s " \
                 "are the three deliberate additions)"
    assert_empty conn[:llm_providers].to_a,
                 "no seeded provider rows (tests + scripts upsert their own — the standing law)"
    assert_empty conn[:web_providers].to_a,
                 "no seeded web provider rows (the standing law)"
  end
end

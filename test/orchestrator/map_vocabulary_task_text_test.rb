# frozen_string_literal: true

require_relative "../test_helper"

# I24 `map-visibility` (I05 DR-16) — THE CODEBOOK: one vocabulary,
# everywhere. Filing is the PROMOTION from map to queue — a filed question
# is owed by its chapter's next work round; the UNFILED are the map. The
# old text said "filed questions are the map — do not work them" while
# SettleQueue's needs side IS the filed set; two fresh quests' settle
# sessions resolved the contradiction by declining to work anything. The
# prompt is a versioned instrument (truth quest K69): the five amended
# rows' text AND provenance are pinned here, and the contradiction is gone
# from EVERY row. The synthesis row is ENTRY 0's (I02 DR-19) and carries no
# filing sentence — it is untouched.
class MapVocabularyTaskTextTest < Minitest::Test
  def conn = @conn ||= Kquest::App["db.gateway"].connection

  ROWS = %w[system-preamble settle corroborate explore survey].freeze
  OLD_CLAUSES = ["filed questions are the map", "do not work them", "nobody works the map",
                 "the map is never owed"].freeze

  def setup
    %w[CALIBRATED_K CALIBRATED_FLOOR ENGINE_CONFIG_DEFAULTS TOOL_CONFIG_DEFAULTS
       PHASE_TASK_TEXTS UI_LISTING_CAPS SURVEY_TOOLS OPERATOR_TOOLS].each do |const|
      Object.send(:remove_const, const) if Object.const_defined?(const)
    end
    load File.expand_path("../../config/db/seeds.rb", __dir__)
  end

  def text(row) = PHASE_TASK_TEXTS.fetch("phase_task_text.#{row}")[1]
  def provenance(row) = PHASE_TASK_TEXTS.fetch("phase_task_text.#{row}")[2]

  def test_the_seeded_rows_mirror_the_seeds_file
    ROWS.each do |row|
      seeded = conn[:tool_config].where(key: "phase_task_text.#{row}").first
      refute_nil seeded, "#{row}'s row exists"
      assert_equal text(row), seeded.fetch(:text_value)
      assert_equal provenance(row), seeded.fetch(:provenance)
    end
  end

  def test_the_preamble_states_the_promotion_and_names_the_forms
    t = text("system-preamble")
    assert_includes t, "Filing is the PROMOTION from map to queue: a question filed beside a " \
                       "chapter is owed by that chapter's next work round; a question nobody has " \
                       "filed is the map (frontier_list lists the frontier, filed or unfiled)."
    assert_includes t, "an unfiled question is never owed: nobody works it; it is FILED beside a " \
                       "chapter to become queue"
    assert_includes t, "pose it beside that chapter in one call (frontier_add " \
                       "chapter_position=<chapter position>) or pose it as an open question first " \
                       "and file that open entry with frontier_file, and move on; a filed " \
                       "question is QUEUE, not map"
    assert_includes t, "THE SYSTEM (every work phase carries this preamble", "the opening is byte-identical"
    assert_includes t, "Repetition is not corroboration", "the untouched clauses stay"
    # I47: the map/queue paragraph is BAND-parameterised, not mode-parameterised
    # (BRIEF §6 L5/L6) — the breadth band works the map's posed-but-untouched
    # questions lightly, and the map proper is the churn band's territory.
    assert_includes t, "In the breadth band the queue is the map's posed-but-untouched questions, " \
                       "worked lightly; the map proper — the never-worked, unfiled entries — is the " \
                       "churn band's territory"
    refute_includes t, "library mode"
  end

  def test_the_settle_row_says_close_what_is_filed_file_what_you_find
    t = text("settle")
    assert_includes t, "Work ONLY the SETTLE QUEUE listed in this prompt: close what's filed; file " \
                       "what you find — the MAP (unfiled) line lists the unfiled map"
    assert_includes t, "pose a new question only when a chapter's answer hinges on it (never " \
                       "re-pose a closed need)"
    refute_includes t, "never build the queue", "the phrase that forbade the queue its producer"
    assert_includes t, "a filed question is QUEUE, not map: the chapter's next settle round owes it"
    assert_includes t, "frontier_file files an existing open entry — a claim with none is refused " \
                       "entry-closed"
    assert_includes t, "does this warrant P?", "the question is unchanged"
  end

  def test_the_four_kind_rows_name_both_filing_forms
    %w[settle corroborate explore survey].each do |row|
      t = text(row)
      assert_includes t, "frontier_add claim=<K-alias> need=<the question> uncertainty=<1–5> " \
                         "relevance=<1–5> chapter_position=<chapter position>", "#{row}: the one-call form"
      assert_includes t, "frontier_file claim=<K-alias> chapter_position=<chapter position> " \
                         "reason=<one sentence>", "#{row}: the file-an-existing-one form"
      assert_includes t, "a filed question is QUEUE, not map", "#{row}: the corrected law"
    end
    refute_includes text("settle"), "the chapter's next work round owes it"
    %w[corroborate explore survey].each do |row|
      assert_includes text(row), "the chapter's next work round owes it", "#{row}: mode-neutral"
    end
  end

  def test_the_contradiction_is_gone_from_every_task_text_row
    PHASE_TASK_TEXTS.each_key do |key|
      t = PHASE_TASK_TEXTS.fetch(key)[1].to_s
      OLD_CLAUSES.each { |clause| refute_includes t, clause, "#{key}'s TEXT still says #{clause.inspect}" }
    end
  end

  def test_every_amended_row_logs_the_instrument_change
    ROWS.each do |row|
      p = provenance(row)
      assert_includes p, "amended 2026-12-05 after the stage-2 live observation on quests 58020251 and b43fa9be (I05 DR-16, a logged instrument change — truth quest K69)", "#{row}"
      assert_includes p, "FILING IS THE PROMOTION from map to queue", row
      assert_includes p, "contradicted SettleQueue, whose needs side IS the filed set", row
      assert_includes p, "frontier_add chapter_position=) is named beside frontier_file", row
    end
    assert_includes provenance("settle"), "I01 DR-24", "the earlier amendments' provenance stays"
    assert_includes provenance("explore"), "I01 DR-26"
    assert_includes provenance("corroborate"), "I01 DR-25"
  end

  def test_only_the_five_rows_changed
    landed = PHASE_TASK_TEXTS.keys - ROWS.map { |r| "phase_task_text.#{r}" }
    landed.each do |key|
      refute_includes PHASE_TASK_TEXTS.fetch(key)[2].to_s, "I05 DR-16",
                      "#{key} is not this entry's row"
    end
    synthesis = PHASE_TASK_TEXTS.fetch("phase_task_text.synthesis")
    assert_includes synthesis[2], "I02 DR-19", "the synthesis row stays ENTRY 0's"
    assert_includes synthesis[1], "cited with the quest's corpus ordinals [^n]"
    descent_drain = PHASE_TASK_TEXTS.fetch("phase_task_text.descent-drain")[1]
    assert_includes descent_drain, "never build the queue",
                    "the drain's law is its own (it closes, it does not grow) — untouched"
  end

  def test_the_prompt_text_abstraction_pin_still_holds
    %w[claim_add evidence_add claim_set].each do |name|
      PHASE_TASK_TEXTS.each do |key, (_, t, _)|
        refute_includes t.to_s, name, "#{key} names #{name}"
      end
    end
  end
end

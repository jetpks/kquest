# frozen_string_literal: true

require_relative "../support/tool_rig"

# THE DELETION AND THE RE-POINT (I50 `proposal-unit`; AC5, note §3, §G5).
#
# The seeder is gone by GREP over the live tree — with exactly one named
# historical exception, a landed migration's comment (a migration is a record,
# never law; BRIEF §11), and `design-archive/` out of scope by the same rule.
#
# And the relevance chain it fed still reaches the embedder — that is the whole
# point of doing the deletion in the same lane: the mechanical claim↔chapter
# ranking embeds `chapters.intent || title` (`SkeletonEmbedder#texts(:chapter)`,
# read by `ChapterClaimLinker#chapters` and `ChapterAdjacencyProposer#chapters`),
# and the seeder was what filled `intent`. Kill the seeder without writing
# `intent` in the new path and the ranking embeds titles-only — or nothing, for
# a quest whose rows are all staged — SILENTLY. So: a chapter ACCEPTED from a
# proposal is enumerated with THE QUESTION'S OWN TEXT as its target; a question
# ACCEPTED from a proposal is enumerated by the `frontier_need` leg with its own
# need; and a staged row is absent from both.
class ChapterSeedDeletedTest < Minitest::Test
  include ToolRig

  PATTERN = "ChapterSeed|chapter_seed|title_for|seed_chapters_from_topic_questions".freeze
  # The one historical exception: a landed migration's comment.
  HISTORICAL = "config/db/migrate/20261202040000_add_chapters.rb".freeze

  FakeBridge = Struct.new(:model_id, :table, :model_row)

  def setup
    mint
    conn[:sessions].where(id: @session[:id]).update(started_at: Sequel.lit("now()"))
    @operator = {
      id: @session.fetch(:id), user_id: @user_id, quest_id: @quest_id,
      phase_id: @session.fetch(:phase_id), model: "test-model", driver: "operator"
    }
  end

  def operator_tool(name)
    Kquest::Tools.build(name, conn: conn, session: @operator, ledger: nil, config: default_config)
  end

  # ── the grep arm ───────────────────────────────────────────────────────

  def test_the_heuristic_survives_only_as_one_landed_migrations_comment
    hits = `git -C #{File.expand_path("../..", __dir__)} grep -nE '#{PATTERN}' -- '*.rb'`
           .lines.reject { |l| l.start_with?("#{HISTORICAL}:") }
    assert_empty hits, "the live Ruby tree names none of it (SEED_GONE_OK's shell arm is the gate)"
    # And the exception is real: the historical line IS there, or the exclusion
    # above would be hiding nothing.
    historical = `git -C #{File.expand_path("../..", __dir__)} grep -nE '#{PATTERN}' -- #{HISTORICAL}`
    assert_equal 1, historical.lines.size, "the one historical line is real, not a vacuous exclusion"
    assert_includes historical, "ChapterSeed"
  end

  def test_the_deleted_files_cannot_be_required
    %w[chapter_seed topic_questions].each do |name|
      assert_raises(LoadError) { require "kquest/#{name == 'chapter_seed' ? 'queries' : 'tools'}/#{name}" }
    end
  end

  def test_the_adjacency_scripts_abort_message_no_longer_names_the_dead_script
    text = File.read(File.expand_path("../../script/propose_chapter_adjacency.rb", __dir__))
    refute_includes text, "seed_chapters_from_topic_questions"
    assert_includes text, "propose", "and it names the live door instead"
  end

  # ── the relevance chain, end to end, after the deletion ────────────────

  def embedder
    Kquest::Queries::SkeletonEmbedder.new(
      conn: conn,
      bridge: FakeBridge.new("92000000-0000-4000-8000-000000000001", "emb_bge_m3_1024",
                             {input_max_chars: 8192})
    )
  end

  def accept_chapter(position)
    conn[:chapters].where(quest_id: @quest_id, position: position).update(state: "active")
  end

  def accept_question(need)
    conn[:frontier_entries].where(quest_id: @quest_id, need: need).update(state: "open")
  end

  def test_an_accepted_chapter_embeds_the_questions_own_text_not_the_title
    execute_tool(build_tool("propose"), question: "whether the 93.6 percent is the policy component",
                                     title: "What the number measures",
                                     expansion: "refinement", reason: "the verdict hinges on it")
    accept_chapter(1)

    targets = embedder.plan(quest_id: @quest_id).fetch(:chapter)
    assert_equal 1, targets.size
    assert_equal "whether the 93.6 percent is the policy component", targets.first[:text],
                 "intent FIRST — the need-text the mechanical ranking embeds (§G5)"
    refute_includes targets.map { |t| t[:text] }, "What the number measures"
  end

  def test_an_accepted_question_embeds_its_own_need_and_a_staged_one_is_absent
    execute_tool(build_tool("propose"), question: "the root chapter", title: "Root",
                                     expansion: "aspect", reason: "r")
    accept_chapter(1)
    execute_tool(build_tool("propose"), question: "the accepted question",
                                     chapter_position: 1, expansion: "aspect", reason: "filed")
    accept_question("the accepted question")
    execute_tool(build_tool("propose"), question: "the staged question",
                                     chapter_position: 1, expansion: "aspect",
                                     reason: "still staged", operator_asked: true)

    needs = embedder.plan(quest_id: @quest_id).fetch(:frontier_need).map { |t| t[:text] }
    assert_includes needs, "the accepted question", "its own need, not a carrier's text"
    refute_includes needs, "the staged question", "a staged row is not embedded"

    # And the Pipeline side enumerates the accepted need through its own leg.
    # (`Pipeline::EmbedBody#need_targets` deliberately keeps EVERY state —
    # "open AND closed needs keep their vectors" — and that file is in
    # `lib/kquest/pipeline/**`, outside this lane's fence and outside §S2's
    # table; measured here, left alone.)
    row = {user_id: @user_id, quest_id: @quest_id}
    enumerated = Kquest::Pipeline::EmbedBody.new(conn: conn).send(:need_targets, row)
                                              .map { |t| t[:text] }
    assert_includes enumerated, "the accepted question"
  end

  def test_the_title_is_the_fallback_when_a_chapter_carries_no_intent
    conn[:chapters].insert(user_id: @user_id, quest_id: @quest_id, position: 1,
                           title: "a title only", intent: nil, state: "active", source: "propose")
    targets = embedder.plan(quest_id: @quest_id).fetch(:chapter)
    assert_equal [{id: conn[:chapters].where(quest_id: @quest_id).get(:id),
                   text: "a title only"}], targets
  end

  # ── the carrier stops being written ────────────────────────────────────

  def test_propose_writes_no_phases_result_key_at_all
    execute_tool(build_tool("propose"), question: "a question", title: "A title",
                                     expansion: "aspect", reason: "r", topic: "the topic")
    text = conn[:phases].where(id: @session.fetch(:phase_id)).get(Sequel.lit("result::text"))
    refute(text && JSON.parse(text).key?("topic_questions"),
           "`propose` never writes the carrier (§S5.2)")
    assert_equal "the topic", conn[:quests].where(id: @quest_id).get(:topic),
                 "but the topic freeze survives — the carrier's one surviving duty"
  end
end

Minitest.after_run { puts "SEED_GONE_OK" }

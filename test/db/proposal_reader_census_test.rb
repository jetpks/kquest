# frozen_string_literal: true

require_relative "../test_helper"

# THE READER CENSUS (I50 `proposal-unit`; AC2's second arm, §S2.1): a 31st
# reader cannot appear silently.
#
# The grep is over the LIVE TREE (`lib/ slices/ app/ script/ config/`, every
# `*.rb`), and it scans the WORKING TREE rather than the index — a new file is
# exactly the shape this gate exists to catch, and `git grep` cannot see an
# untracked one. The frozen set below is §S2's table, file by file, with the
# row numbers each file serves. Adding a reader means editing this list, on
# purpose, in a diff the judge reads.
#
# DELETED, so their absence is asserted too: `Queries::ChapterSeed` (§S2 row
# 30), its backfill script and the `topic_questions` batch tool.
class ProposalReaderCensusTest < Minitest::Test
  # The four patterns every chapters read must match (§S2.1).
  PATTERNS = ['[:chapters]', '["chapters"]', 'FROM chapters', 'JOIN chapters'].freeze

  # §S2's table, as files: the row numbers each one serves.
  READERS = {
    "lib/kquest/queries/contracted_outline.rb"            => [1],
    # I61 `section-drafts`, R2: the ONE section reader's position→id map for
    # the chapter identity — the outline payload names a chapter by position
    # and title only (chapter_facts carries no id). Ruled in flight (I61).
    "lib/kquest/queries/section_drafts.rb"                 => [33],
    # I61 `section-drafts`, §S2.6: the probe and the scripted quest MINT
    # CHAPTER 1 (their scripted report_draft calls address the chapter's
    # position). Ruled in flight (I61).
    "lib/kquest/orchestrator/ladder.rb"                     => [33],
    "script/scripted_quest_run.rb"                          => [33],
    "lib/kquest/queries/chapter_coverage.rb"              => [2, 3, 4, 9],
    "lib/kquest/queries/settle_queue.rb"                  => [5],
    "lib/kquest/queries/corroborate_queue.rb"             => [6],
    "lib/kquest/queries/chapter_map.rb"                   => [8, 23],
    "lib/kquest/queries/surprise_sample.rb"               => [10, 24],
    "lib/kquest/queries/question_tree.rb"                 => [11, 12, 13],
    "lib/kquest/queries/theta.rb"                         => [14, 19],
    "lib/kquest/queries/skeleton_embedder.rb"             => [15],
    "lib/kquest/queries/chapter_claim_linker.rb"          => [16],
    "lib/kquest/queries/chapter_adjacency_proposer.rb"    => [17],
    "lib/kquest/orchestrator/phase_contract.rb"           => [18, 19, 20],
    "lib/kquest/orchestrator/briefing_contract.rb"        => [21],
    "slices/quest/actions/briefing_index.rb"              => [22],
    "slices/graph/actions/frontier_index.rb"              => [23],
    "slices/graph/actions/chapter_claim_unlink.rb"        => [27],
    "slices/graph/actions/frontier_assign_chapter.rb"     => [28],
    "lib/kquest/tools/node_get.rb"                        => [27],
    "lib/kquest/tools/creation_common.rb"                 => [25, 26],
    "lib/kquest/tools/frontier_add.rb"                     => [25],
    "lib/kquest/tools/frontier_file.rb"                   => [25],
    "script/link_claims_from_report.rb"                   => [29],
    # §S2 rows 20–22's re-point and the three verbs this iteration adds: the
    # writers and the shared law are chapters readers in their own right.
    "lib/kquest/tools/propose.rb"                         => [20, 22],
    "lib/kquest/tools/proposal_common.rb"                 => [25, 28],
    "lib/kquest/tools/dispose.rb"                         => [28],
    "lib/kquest/tools/edit.rb"                            => [28],
    # The DDL itself: the migration's honest `down` counts the staged rows.
    "config/db/migrate/20261209090000_proposal_unit.rb"   => [31],
    # I51 `briefing-pen` (Spec §S1.4 / AC4; fence extension F-3, 2026-12-07):
    # THE FINALIZE ZERO GUARD'S COUNT of accepted chapters — the same read the
    # briefing page's `can_finalize` renders, so the door and the page cannot
    # disagree. Disposition **EXCL** with the accepted-scope predicate
    # (`state = 'active'`): a staged or retired chapter is not scope (BRIEF §6
    # L3). `OperatorWrite.finalize_briefing!` calls this reader for the guard
    # rather than counting itself, which is why that module is NOT a row here.
    "lib/kquest/queries/briefing_state.rb"                => [32],
    # I56 `stop-dial-conformance` (Spec §S2.1, AC7): the ONE staged-count
    # reader — `v_staged_proposals` resolves only through it (chapters in
    # `proposed` PLUS frontier_entries in `proposed`; the pace's anchored
    # count is a different question and is not re-pointed). The
    # `staged-wait` rows' guard and the frozen pause reason both read it.
    "lib/kquest/queries/staged_proposals.rb"              => [33],
    # I59 `rivals` (Spec §S1.5, AC4): THE BLIND-SPOT READER — "how many
    # questions have no rival", counted never owed (L23 as amended). Row 34.
    # Disposition **EXCL**: the metric reads the non-`proposed` members only
    # (its exclusion mirrors the accepted-scope complement), takes the
    # caller's ONE outline payload, and its public surface is `call` alone —
    # no gate, no route, no reader-with-no-caller.
    "lib/kquest/queries/blind_spot.rb"                    => [34],
    # I65 `ladder-assembly` (Spec §S2.5, AC10): THE HONESTY FRAME — the
    # artifact's head renders the θ per chapter. Row 35. Disposition **EXCL**:
    # the scan's `[:chapters]` arm matches the ONE coverage payload's
    # `chapters` key (`SectionCoverage`'s rows, consumed — never a direct
    # chapters table read); the reference module's public surface is
    # `render` alone.
    "lib/kquest/queries/honesty_frame.rb"                 => [35],
    # I65 `ladder-assembly` (Spec §S2.6, AC2): the runner's D6 chapter stamps
    # and the ladder's `outline_title_of` — the mint's carrier names the
    # chapter by its title. Row 36. Disposition **EXCL**: a position-keyed
    # TITLE read, never written; the owed reader stays `SectionDrafts`.
    "lib/kquest/orchestrator/phase_runner.rb"             => [36],
    # I65 `ladder-assembly` (Spec §S2.5, AC10): the binder's frontier block
    # reads the ONE coverage payload's chapters (`compose_frontier_block`).
    # Row 37. Disposition **EXCL**: the scan arm matches the payload key —
    # no direct chapters table read in the binder.
    "lib/kquest/tools/report_bind.rb"                     => [37],
    # I65 `ladder-assembly` (Spec §S1/§S2.3): the level reply names the
    # chapter by its title (`level_reply`'s position-keyed read). Row 38.
    # Disposition **EXCL**: a title read for the reply line, never written.
    "lib/kquest/tools/section_review.rb"                  => [38]
  }.freeze

  DELETED = %w[lib/kquest/queries/chapter_seed.rb
               script/seed_chapters_from_topic_questions.rb
               lib/kquest/tools/topic_questions.rb].freeze
  DELETED_TESTS = %w[test/queries/chapter_seed_test.rb
                     test/queries/chapter_seed_initials_test.rb
                     test/queries/chapter_seed_referenced_test.rb
                     test/tools/topic_questions_test.rb].freeze

  def repo_root = File.expand_path("../..", __dir__)

  def scan
    dirs = %w[lib slices app script config]
    dirs.flat_map { |d| Dir[File.join(repo_root, d, "**", "*.rb")] }
        .select do |path|
          text = File.read(path)
          PATTERNS.any? { |p| text.include?(p) } ||
            text.match?(/\[:chapters\]|\["chapters"\]/) ||
            text.match?(/(FROM|JOIN)\s+chapters/i)
        end
        .map { |path| path.delete_prefix("#{repo_root}/") }
        .sort
  end

  def test_the_frozen_reader_set_is_exactly_what_the_tree_carries
    assert_equal READERS.keys.sort, scan,
                 "a new reader of `chapters` fails this gate instead of escaping §S2's enumeration " \
                 "(add it to the table above AND to §S2)"
  end

  def test_the_deleted_seeder_and_the_batch_tool_are_gone_from_the_tree
    (DELETED + DELETED_TESTS).each do |path|
      refute File.exist?(File.join(repo_root, path)), "#{path} is deleted, not weakened"
    end
  end

  # The census's own soundness: a file that DOES read chapters must be found by
  # the scan (a pattern that stopped matching would read as a silent pass).
  def test_the_scan_matches_a_file_that_really_does_read_chapters
    assert_includes scan, "lib/kquest/queries/chapter_map.rb"
    assert_includes scan, "lib/kquest/orchestrator/phase_contract.rb"
    refute_includes scan, "lib/kquest/engine/tool_harness.rb"
  end
end

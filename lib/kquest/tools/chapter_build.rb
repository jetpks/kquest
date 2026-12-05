# frozen_string_literal: true

module Kquest
  module Tools
    # γ of ruling B′ (I01 DR-30; the operator's amendment of ruling B,
    # 2026-12-04): the builder DECLARES the chapters it worked — "this round
    # worked question N". One `chapter_builds` row per declaration
    # {quest, chapter, phase = the calling session's phase, note}; the
    # `frontier_entries.spawned_by_phase_id` process-note shape: APPENDED,
    # never overwritten. A chapter with a declaration is BUILT for the
    # coverage gate even when the round minted nothing (the staged sources
    # were silent — the note says so, and a filed need carries the openness).
    #
    # The chapter is the structural referent: resolved and validated BEFORE
    # the write through the ONE helper (CreationCommon#resolve_chapter!) in
    # the `frontier_file` order — note-empty first (the note IS the
    # declaration), then unknown-chapter, then chapter-retired. The insert
    # is CONFLICT-IDEMPOTENT (I09) on uq_chapter_builds_chapter_phase: a
    # second declaration of the SAME chapter in the SAME phase re-reads the
    # standing row — the note is NOT rewritten — and the answer says so. A
    # new round (a new phase row) may declare again: the history is per
    # round. The answer's LAST line is the coverage reading — what became of
    # the chapter — rendered from the ONE reader (ChapterCoverage) so the
    # model sees the gate's own vocabulary.
    class ChapterBuild < Base
      include CreationCommon

      tool_name "chapter_build"

      parameters do
        {"type" => "object",
         "properties" => {
           "chapter_position" => {"type" => "integer", "minimum" => 1},
           "note" => {"type" => "string"}
         },
         "required" => %w[chapter_position note]}
      end

      def mutates? = true

      def execute(**args)
        note = args[:note].to_s
        refuse("chapter_build", "note-empty") if note.strip.empty?

        chapter = resolve_chapter!("chapter_build", args)
        coverage = Kquest::Queries::ChapterCoverage.new(conn: conn)

        id = conn[:chapter_builds]
               .insert_conflict(target: [:chapter_id, :phase_id], do_nothing: true)
               .insert(user_id: user_id, quest_id: quest_id, chapter_id: chapter[:id],
                       phase_id: phase_id, note: note.strip)
        status = coverage.status_line(quest_id: quest_id, chapter: chapter)
        if id.nil?
          standing = conn[:chapter_builds].where(chapter_id: chapter[:id], phase_id: phase_id).first
          return "chapter_build: chapter #{chapter.fetch(:position)} (\"#{chapter.fetch(:title)}\") " \
                 "was already declared this round — #{standing.fetch(:note)} — the declaration is " \
                 "append-only per round; the note is not rewritten\n#{status}"
        end

        "chapter_build: chapter #{chapter.fetch(:position)} (\"#{chapter.fetch(:title)}\") declared " \
          "built this round — #{note.strip}\n#{status}"
      end
    end
  end
end

# frozen_string_literal: true

require_relative "../../../lib/kquest/queries/question_tree"

module Graph
  module Actions
    # POST /quests/:quest_id/frontier/:entry_id/chapter — file an open
    # question beside a chapter (or unfile it: an empty `chapter_id`). This is
    # the map's one safe intervention (stage 1 step (3) of the quest
    # restructure): it sets `frontier_entries.chapter_id` and nothing else —
    # the entry stays on the map, still owed nothing; it just sits beside the
    # chapter whose work it informs. Reversible by the same door. Sets operator
    # provenance (chapter_set_by='operator', reason cleared). Owner-only
    # (`OperatorWrite.owner_quest!`); the quest-scoped FK refuses a chapter in
    # another quest before it lands.
    class FrontierAssignChapter < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)
        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        entry_id = req.params[:entry_id]
        entry = conn[:frontier_entries].where(id: entry_id, quest_id: quest_id).first
        return halt_not_found(res) unless entry

        # A BRANCH IS FILED BY ITS ROOT (I48 `question-tree`; BRIEF §3): a
        # descent inherits its root's chapter by the walk, so this door must
        # not write a second tree position — taught in-band, never left to
        # `ck_frontier_parent_exclusive` as a raw 500.
        position = Kquest::Queries::QuestionTree.new(conn: conn).position(entry_id: entry_id)
        if position && position[:parent_id]
          message = "Q#{position.fetch(:question_seq)} is a descent of Q#{position.fetch(:root_seq)} — " \
                    "a branch is filed by its ROOT: file Q#{position.fetch(:root_seq)} beside the " \
                    "chapter, and this question inherits it"
          res.flash["alert"] = message
          return halt_unprocessable(res, [message])
        end

        raw = req.params[:chapter_id].to_s.strip
        chapter_id = raw.empty? ? nil : raw
        if chapter_id
          chapter = conn[:chapters].where(id: chapter_id, quest_id: quest_id).first
          unless chapter
            res.flash["alert"] = "no such chapter in this quest"
            return halt_unprocessable(res, ["no such chapter in this quest"])
          end

          # THE SAME TEACHING THE TOOLS GIVE (I50 `proposal-unit` §S2 row 28):
          # a need filed beside a STAGED (or retired, or further-work) chapter
          # would vanish from the map's grouping the moment the chapter is
          # rejected — it is the one operator door that could file beside a
          # staged chapter, so it is the one that must refuse. The facts and
          # the fix are `frontier_file`'s frozen `chapter-retired` line,
          # rendered in this surface's own voice (a slice never prints a tool
          # `REFUSAL:` prefix — no slice does).
          unless chapter.fetch(:state) == "active"
            message = "chapter #{chapter.fetch(:position)} " \
                      "(\"#{chapter.fetch(:title)}\") is #{chapter.fetch(:state)} — its " \
                      "question is not being asked, so nothing files beside it; file the " \
                      "question beside an ACTIVE chapter whose answer hinges on it"
            res.flash["alert"] = message
            return halt_unprocessable(res, [message])
          end
        end

        # Operator provenance: the override IS the reason, so a model's reason goes.
        conn[:frontier_entries].where(id: entry_id).update(
          chapter_id: chapter_id, chapter_set_by: chapter_id ? "operator" : nil, chapter_reason: nil
        )
        notice = if chapter_id
                   "filed beside: #{chapter[:position]}. #{chapter[:title]}"
                 else
                   "unfiled — back on the map"
                 end
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/frontier", notice: notice)
      end

      private

      def conn = gateway.connection
    end
  end
end

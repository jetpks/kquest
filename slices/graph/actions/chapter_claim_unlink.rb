# frozen_string_literal: true

module Graph
  module Actions
    # POST /quests/:quest_id/chapter_claims/:link_id/unlink — the review
    # door for a claim↔chapter link (stage 1 step (5)): the model (or the
    # report) proposed it with a reason; the operator glances and undoes.
    # Deletes the link row — the unlink IS the record, symmetric with the
    # needs door's unfile. Owner-only; the chapter's other links and the
    # claim are untouched; re-proposing is one run of the linker.
    class ChapterClaimUnlink < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)
        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        link = conn[:chapter_claims].where(id: req.params[:link_id], quest_id: quest_id).first
        return halt_not_found(res) unless link

        chapter = conn[:chapters].where(id: link[:chapter_id]).first
        conn[:chapter_claims].where(id: link[:id]).delete
        redirect_back_with_flash(req, res, fallback: "/quests/#{quest_id}/frontier",
                                 notice: "unlinked K#{conn[:claims].where(id: link[:claim_id]).first[:quest_seq]} " \
                                          "from #{chapter[:position]}. #{chapter[:title]}")
      end

      private

      def conn = gateway.connection
    end
  end
end

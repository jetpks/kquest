# frozen_string_literal: true

require_relative "../../../lib/kquest/queries/report_baseline"

module Reports
  module Actions
    # GET /quests/:quest_id/report/baseline — the PROMISE's download door (I55
    # `frozen-artifact`, Spec §S10). The baseline artifact is the document that
    # explains itself: the accepted skeleton, empty of content, exactly as it stood
    # at Finalize. `report_body.rb` one table over, and deliberately the same shape —
    # visibility-gated, the row looked up by `quest_id`, the address resolved by
    # `Kquest::Queries::ReportBaseline` (which resolves through
    # `BlobUploader.location_for`, the ONE place an address is written), the bytes
    # read at that address by the one reader.
    #
    # The FILENAME is the resolver's basename (`v000-baseline-<b58>.md`), never
    # re-derived here — the same law `report_body` follows (§G4 D9: the quest's uuid
    # has left the last operator-visible report string that carried one, and it stays
    # out of this one).
    #
    # A quest with no promise is a 404 (a row's absence is the page's business — it
    # renders the ladder's sentence; the DOOR has nothing to serve), and so is a row
    # whose object is gone: `Shrine::FileNotFound` is the missing-blob class every
    # report door already answers with.
    class ReportBaselineBody < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        return halt_not_found(res) unless Kquest::Ui::Visibility.visible_quest?(
          conn, user_id: user.id, quest_id: quest_id
        )

        row = Kquest::Queries::ReportBaseline.for_quest(conn, quest_id: quest_id)
        return halt_not_found(res) unless row

        body = Kquest::Queries::ReportBaseline.artifact(conn, row)
        location = Kquest::Queries::ReportBaseline.location(conn, id: row.fetch(:id))

        res.status = 200
        res.headers["content-type"] = "text/markdown; charset=utf-8"
        res.headers["content-disposition"] =
          "attachment; filename=\"#{File.basename(location)}\""
        res.body = body
      rescue Shrine::FileNotFound
        halt_not_found(res)
      end

      private

      def conn = gateway.connection
    end
  end
end

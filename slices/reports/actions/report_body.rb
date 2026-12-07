# frozen_string_literal: true

module Reports
  module Actions
    # GET /quests/:quest_id/report/versions/:version_seq/body — the ONE
    # read-only action on the report view (I16 Part 7): the body blob streamed
    # as an attachment THROUGH THE UPLOADER SEAM — the store address is resolved
    # by `Pipeline::ReadReport.location` from `BlobUploader.location_for`, the
    # ONE place a report address is written (I52 `report-identity` §AC3). The DB
    # column's body_blob_key is CHECK-law bookkeeping, NOT the store address, and
    # the download FILENAME is now that address's basename — the quest's uuid has
    # left the last operator-visible report string that carried one (§G4 D9).
    # Draft/bind/flip/import-mark are I17's.
    class ReportBody < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        return halt_not_found(res) unless Kquest::Ui::Visibility.visible_quest?(
          conn, user_id: user.id, quest_id: quest_id
        )

        version_seq = Integer(req.params[:version_seq].to_s, 10)
        version = conn[:report_versions].where(quest_id: quest_id, version_seq: version_seq).first
        return halt_not_found(res) unless version

        # The ONE canonical report-body read — Kquest::Pipeline::ReadReport
        # (a UTF-8-tagged string whose bytes equal the blob's; the door's
        # missing-blob behavior is unchanged). The NAME is the resolver's, never
        # re-derived here: `location` is `call`'s own source (§AC3.4).
        body = Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version.fetch(:id))
        location = Kquest::Pipeline::ReadReport.location(
          conn: conn, report_version_id: version.fetch(:id)
        )

        res.status = 200
        res.headers["content-type"] = "text/markdown; charset=utf-8"
        res.headers["content-disposition"] =
          "attachment; filename=\"#{File.basename(location)}\""
        res.body = body
      rescue ArgumentError, TypeError
        halt_not_found(res)
      end

      private

      def conn = gateway.connection
    end
  end
end

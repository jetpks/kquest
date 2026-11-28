# frozen_string_literal: true

module Quest
  module Actions
    # GET /quests/:quest_id/briefing/agenda/:source_id — ONE staged agenda
    # source's snapshot text, for the briefing page's expand-under rows (the
    # 2026-11-27 UI revamp; the evidence_span precedent's sibling: read
    # through the landed BlobUploader reconstitution, JSON not an Inertia
    # page — the briefing stays the operator's context; the content is a
    # peek, fetched lazily so thirty staged pages never ride the page
    # props). OWNER-gated like every briefing door; the quest's MEMBERSHIP
    # in the source is required (a source the quest never staged is a 404,
    # not a leak).
    class BriefingAgendaSource < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        source_id = req.params[:source_id]
        return halt_not_found(res) unless conn[:quest_sources].where(
          quest_id: quest_id, source_id: source_id, user_id: user.id
        ).first

        source = conn[:sources].where(id: source_id, user_id: user.id).first
        return halt_not_found(res) unless source

        render_json(res, {
                     source_id: source.fetch(:id), urn: source.fetch(:urn),
                     url: source.fetch(:url), title: source.fetch(:title),
                     role: source.fetch(:role), char_count: source.fetch(:snapshot_char_count),
                     snapshot_text: snapshot_text(source)
                   })
      end

      private

      def conn = gateway.connection

      # The snapshot bytes as UTF-8 text. The web wire's JSON sometimes
      # comes back without a charset, so staged pages can be tagged
      # ASCII-8BIT while their BYTES are valid UTF-8 (the 2026-11-27 shakedown
      # 500: '\xC2' from ASCII-8BIT to UTF-8 at JSON.generate — a wiki page's
      # '·' middot). Retag, then scrub anything genuinely invalid — the door
      # serves text, never a 500, and the blob keeps the verbatim bytes.
      def snapshot_text(source)
        raw = Kquest::BlobUploader.uploaded_file(
          JSON.generate({"id" => Kquest::BlobUploader.location_for(
            :snapshot, user: source.fetch(:user_id), source_urn: source.fetch(:urn)
          ), "storage" => "store"})
        ).read
        raw = raw.force_encoding("UTF-8") if raw.encoding == Encoding::ASCII_8BIT
        raw.scrub("�")
      end
    end
  end
end

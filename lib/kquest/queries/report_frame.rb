# frozen_string_literal: true

require_relative "../engine/error"
require_relative "../pipeline/read_report"
require_relative "honesty_frame"

module Kquest
  module Queries
    # THE REPORT PAGE'S FRAME, READ FROM THE STANDING VERSION'S OWN ARTIFACT
    # (I65 `ladder-assembly`, ruling R16; plan ENTRY 3: "the report page's front
    # matter shows the frame as rendered").
    #
    # THE LAW THIS OBJECT SERVES. The frame is composed by the binder at bind
    # time (`HonestyFrame.render` inside `report_bind`, BEFORE the scans) and is
    # never re-derived for the page: this reader slices the frame REGION out of
    # the version's own bytes — the markdown between
    # `Kquest::Queries::HonestyFrame::BEGIN_MARKER` and `…END_MARKER`, EXCLUSIVE,
    # the markers never travelling to the page (the app's ONE markdown law
    # renders an HTML comment as escaped text, so a raw artifact would print the
    # markers as prose). One reader, one slice; the page words nothing and
    # derives nothing.
    #
    # THE REGION IS A WHOLE-LINE LAW (the outline region's, I55). The frame's
    # markers are alone on their lines, and nothing else is: a title's bytes can
    # carry the marker STRING inline (`one()` collapses whitespace runs, never
    # markup), so a substring scan could read a hostile title as the frame's end.
    # Lines, whole-line equality — an inline marker forges nothing.
    #
    # THREE ABSENCES, NAMED, NEVER FABRICATED (the landed `FrozenOutline.
    # for_version` shape):
    #
    #   draft          `version[:bound_at]` is nil — a draft carries prose, not a
    #                  bound frame.
    #   missing_object the object is gone (`Shrine::FileNotFound`) — the bytes
    #                  are the record; they were never moved.
    #   pre_artifact   the object reads but carries no frame — bound before the
    #                  artifact carried one.
    #
    # A TRUNCATED frame (a begin marker whose end marker never comes) RAISES
    # `Kquest::Engine::Error` — "the artifact is unreadable" and "the artifact
    # has no frame" are different facts, and neither may be flattened into the
    # other. Nothing here is written; the read is total and side-effect-free.
    #
    # THE ADDRESS IS THE RESOLVER'S (§S3, I52 §AC3): `Pipeline::ReadReport.call`
    # for the bytes — one address writer, one resolver, no second spelling here.
    class ReportFrame
      # The three sentences — FROZEN, rendered verbatim by the page (the server
      # says the words; the page detects nothing).
      DRAFT = "version %d is a draft — a draft carries prose, not a bound frame; " \
              "bind it to freeze the artifact"
      MISSING_OBJECT = "no stored artifact at %s — version %d was bound before the " \
                       "report-identity migration moved the addresses; its frame cannot " \
                       "be read (the bytes are the record; they were never moved)"
      PRE_ARTIFACT = "no frame in version %d — it was bound before the artifact carried one"

      class << self
        # `version` is a `report_versions` row the caller already holds (the
        # FrozenOutline shape: the row comes from the caller's hand, no lookup
        # here). Returns `{version_seq:, present:, reason:, sentence:, markdown:}`.
        def for_version(conn:, version:)
          seq = version.fetch(:version_seq)
          if version[:bound_at].nil?
            return absent(seq, "draft", format(DRAFT, seq))
          end

          address = Kquest::Pipeline::ReadReport.location(conn: conn,
                                                          report_version_id: version.fetch(:id))
          text = begin
            Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version.fetch(:id))
          rescue Shrine::FileNotFound
            return absent(seq, "missing_object", format(MISSING_OBJECT, address, seq))
          end

          markdown = region(text)
          return absent(seq, "pre_artifact", format(PRE_ARTIFACT, seq)) if markdown.nil?

          {version_seq: seq, present: true, reason: nil, sentence: nil, markdown: markdown}
        end

        private

        # The frame REGION: the artifact's own bytes between the frame module's
        # own markers — EXCLUSIVE, the surrounding blank lines stripped, never a
        # re-render. Nil when no begin marker stands (a pre-frame artifact);
        # raises when the begin marker is never closed (a truncated artifact is
        # corruption, never an absence).
        def region(text)
          lines = text.to_s.lines(chomp: true)
          begin_at = lines.index(HonestyFrame::BEGIN_MARKER)
          return nil unless begin_at

          body = lines[(begin_at + 1)..] || []
          end_at = body.index(HonestyFrame::END_MARKER)
          if end_at.nil?
            raise Kquest::Engine::Error,
                  "the honesty frame begins at #{HonestyFrame::BEGIN_MARKER} but no " \
                  "#{HonestyFrame::END_MARKER} line follows — the artifact is truncated; " \
                  "a truncated artifact is corruption, never an absent frame"
          end

          body[0...end_at].join("\n").sub(/\A\n+/, "").sub(/\n+\z/, "")
        end

        def absent(seq, reason, sentence)
          {version_seq: seq, present: false, reason: reason, sentence: sentence, markdown: nil}
        end
      end
    end
  end
end

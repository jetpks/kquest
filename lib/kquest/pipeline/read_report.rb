# frozen_string_literal: true

require "json"

module Kquest
  module Pipeline
    # The ONE canonical report-body read (ReadSnapshot's sibling — the
    # 2026-11-30 shakedown law: the same bug twice at two seams. The blob
    # store's file-system backend serves bytes as ASCII-8BIT, so a report
    # body whose bytes are valid UTF-8 arrives mis-tagged at every raw
    # reader; report_draft's merge then stored a BINARY-tagged body and the
    # next UTF-8-tagged section blew `Encoding::CompatibilityError` at the
    # concatenation). Every `:report` consumer reads through here: retag to
    # UTF-8 and serve text — a report body is TEXT by construction (the
    # only writers are report_draft/report_bind with UTF-8 Ruby strings),
    # so the retag is lossless, never a rewrite. Over bytes that are NOT
    # valid UTF-8 the read is LOUD — the error propagates and the stored
    # bytes stay the record; a report body is never repaired in flight.
    # `Shrine::FileNotFound` propagates too: the missing blob is the
    # caller's class (report_draft's first write), never this reader's.
    #
    # IT IS ALSO THE ADDRESS RESOLVER (I52 `report-identity`, §AC3/§G4 D7).
    # A report address needs three facts — the PARENT quest's handle, the
    # object's own handle, and the version sequence — and a version row carries
    # the last two plus only the quest's uuid. Rather than let every caller
    # re-derive the join, this reader resolves through
    # `BlobUploader.location_for`, the one place an address is written; there is
    # no second spelling of `reports/…` in the tree for a caller to drift into.
    # `call` is built on `location`, so a door that only wants the NAME (the
    # download filename) asks for the name and never re-derives it.
    module ReadReport
      module_function

      def call(conn:, report_version_id:)
        location = self.location(conn: conn, report_version_id: report_version_id)
        raw = Kquest::BlobUploader.uploaded_file(
          JSON.generate({"id" => location, "storage" => "store"})
        ).read
        text = raw.force_encoding(Encoding::UTF_8)
        unless text.valid_encoding?
          raise Kquest::Engine::Error,
                "report body blob #{location} " \
                "is not valid UTF-8 — a report body is text by construction " \
                "(every writer stores a UTF-8 Ruby string); refusing " \
                "to read over invalid bytes (the bytes are the record)"
        end
        text
      end

      # The ONE resolution (§G4 D6): the id here is taken FROM A ROW ALREADY IN
      # HAND (every caller passes `version.fetch(:id)`), so the lookup is exact —
      # `where(id:)`, never `lower(id)`. A handle that arrives from OUTSIDE is
      # `Identity.report_version_for`'s job, and that one goes through `lower()`
      # because APFS + Shrine are case-insensitive.
      def location(conn:, report_version_id:)
        row = conn[:report_versions]
              .where(id: report_version_id)
              .select(:id, :version_seq, :quest_id).first
        raise Kquest::Engine::Error,
              "read_report: no report version #{report_version_id.inspect}" if row.nil?

        quest_handle = conn[:quests].where(id: row[:quest_id]).get(:handle)
        Kquest::BlobUploader.location_for(
          :report, quest_handle: quest_handle,
          report_handle: row[:id], version_seq: row[:version_seq]
        )
      end
    end
  end
end

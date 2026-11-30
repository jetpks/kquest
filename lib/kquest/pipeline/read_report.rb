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
    module ReadReport
      module_function

      def call(report_version_id:)
        location = Kquest::BlobUploader.location_for(
          :report, report_version_id: report_version_id
        )
        raw = Kquest::BlobUploader.uploaded_file(
          JSON.generate({"id" => location, "storage" => "store"})
        ).read
        text = raw.force_encoding(Encoding::UTF_8)
        unless text.valid_encoding?
          raise Kquest::Engine::Error,
                "report body blob reports/#{report_version_id} " \
                "is not valid UTF-8 — a report body is text by construction " \
                "(every writer stores a UTF-8 Ruby string); refusing " \
                "to read over invalid bytes (the bytes are the record)"
        end
        text
      end
    end
  end
end

# frozen_string_literal: true

require "json"

module Kquest
  module Pipeline
    # The ONE canonical snapshot read (the 2026-11-28 shakedown law, born
    # from the same bug twice: the web wire's JSON sometimes arrives without
    # a charset, so staged snapshots can carry VALID UTF-8 BYTES tagged
    # ASCII-8BIT — the briefing door 500'd first, then source_read died on
    # C9 the moment the agent tried to read a fetched source). Every blob
    # consumer reads through here: retag, scrub, serve text — never an
    # encoding error, never a 500, and the blob keeps the verbatim bytes.
    module ReadSnapshot
      module_function

      def call(user_id:, source_urn:)
        location = Kquest::BlobUploader.location_for(:snapshot, user: user_id,
                                                                source_urn: source_urn)
        raw = Kquest::BlobUploader.uploaded_file(
          JSON.generate({"id" => location, "storage" => "store"})
        ).read
        raw = raw.force_encoding(Encoding::UTF_8) if raw.encoding == Encoding::ASCII_8BIT
        raw.scrub("")
      end
    end
  end
end

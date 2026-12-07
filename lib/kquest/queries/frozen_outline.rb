# frozen_string_literal: true

require_relative "../engine/error"
require_relative "../pipeline/read_report"
require_relative "contracted_outline"
require_relative "outline_region"

module Kquest
  module Queries
    # A VERSION'S OUTLINE, READ FROM ITS OWN ARTIFACT (I55 `frozen-artifact`;
    # plan ENTRY 4, Spec §S6/§S8; BRIEF §6 L22 — "recomputed at writing time,
    # frozen per report version").
    #
    # THE LAW THIS OBJECT SERVES. The outline tab has two meanings and this file
    # is the second one: `GET …/report` (no `?version=`) reads the TREE through
    # `ContractedOutline` — the live document the operator steers from — while
    # `GET …/report?version=N` reads VERSION N's artifact, which carries the
    # outline as it stood when the version was bound (§D6). One prop that meant
    # both would be a lie in one of the two directions, and a per-version page
    # that re-derived from the tree and called it frozen is precisely the drift
    # this entry exists to prevent. So this file makes **no tree read at all**:
    # no `ContractedOutline#call`, no `v_question`, no chapter.
    #
    # FOUR ARMS, NO FIFTH (§S6), and each absence is NAMED, never fabricated:
    #
    #   draft          `version[:bound_at]` is nil — a draft carries prose, not a
    #                  bound outline.
    #   missing_object the object is gone (`Shrine::FileNotFound`) — the pre-I52
    #                  dev blobs that the address migration left behind, named as
    #                  what it is (the bytes are the record; they were never moved).
    #   pre_artifact   the object reads but carries no region — bound before the
    #                  artifact carried one.
    #   present        the region parses; the payload rides whole, with the reader's
    #                  frozen `label` sentences re-attached (they are the reader's
    #                  constants, never stored — §S1's "what the payload is NOT").
    #
    # A CORRUPT region (truncated markers, invalid JSON, an unknown tag or key)
    # RAISES `Kquest::Engine::Error` out of `OutlineRegion` — it is never flattened
    # into an absence. "The artifact is unreadable" and "the artifact has no
    # outline" are different facts and the page must not be able to confuse them.
    #
    # THE ADDRESS IS THE RESOLVER'S (§S3, I52 §AC3): `Pipeline::ReadReport.location`
    # from the version row in hand, then `ReadReport.call` for the bytes — one
    # address writer, one resolver, no second spelling here.
    class FrozenOutline
      # §S6's three sentences — FROZEN, rendered verbatim by the page (the server
      # says the words; the page detects nothing).
      DRAFT = "version %d is a draft — a draft carries prose, not a bound outline; " \
              "bind it to freeze the artifact"
      MISSING_OBJECT = "no stored artifact at %s — version %d was bound before the " \
                       "report-identity migration moved the addresses (the bytes are the " \
                       "record; they were never moved)"
      PRE_ARTIFACT = "no outline in version %d — it was bound before the artifact carried one"

      class << self
        # `version` is a `report_versions` row the caller already holds (§S6: "reads
        # the version row from the caller's hand"). Returns
        # `{version_seq:, present:, reason:, sentence:, outline:}`; NO tree read.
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

          payload = Kquest::Queries::OutlineRegion.parse(text)
          return absent(seq, "pre_artifact", format(PRE_ARTIFACT, seq)) if payload.nil?

          {version_seq: seq, present: true, reason: nil, sentence: nil,
           outline: payload.merge(quest_id: version.fetch(:quest_id),
                                  # The reader's frozen constants, re-attached at read time
                                  # (§S1) — the same four sentences the live tab renders, so
                                  # the two tabs cannot word the same document differently.
                                  label: Kquest::Queries::ContractedOutline::LABELS)}
        end

        private

        def absent(seq, reason, sentence)
          {version_seq: seq, present: false, reason: reason, sentence: sentence, outline: nil}
        end
      end
    end
  end
end

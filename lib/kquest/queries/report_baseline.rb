# frozen_string_literal: true

require "digest"
require "json"
require "stringio"
require_relative "../engine/error"
require_relative "../identity"
require_relative "../pipeline/read_report"
require_relative "briefing_state"
require_relative "contracted_outline"
require_relative "outline_region"

module Kquest
  module Queries
    # THE QUEST'S PROMISE — the accepted skeleton, frozen once (I55
    # `frozen-artifact`; plan ENTRY 4, Spec §S3/§S4/§S6; note-20261207T0414Z
    # §2.7, ruled with the operator in full). ONE writer, ONE reader of
    # `report_baselines` and of the artifact it names.
    #
    # WHAT THE PROMISE IS. Finalize ACCEPTS the skeleton (I51: the terminus is a
    # fact on the briefing session's row). The accepted skeleton is what the build
    # was derived from, so it is an ARTIFACT —
    # `reports/quest-<b58>/v000-baseline-<b58>.md`, the rendered outline region and
    # nothing else (no prose: the outline says everything the promise can say) —
    # and exactly ONE row names it (`uq_report_baselines_quest`). Before this file
    # the promise existed only as `chapters` rows that a later edit keeps changing;
    # after it, the promise is frozen and the live outline is compared to it by
    # TITLE (§S10), never silently.
    #
    # THE FOUR LAWS THIS FILE OWNS:
    #
    #   FINALIZE NEVER LIES (§S4). `write!` runs inside the Finalize command's own
    #   transaction, and INSIDE it the blob is written BEFORE the row. If the
    #   artifact cannot be stored, `write!` raises and the whole Finalize is refused:
    #   `finalized_at` stays NULL and nothing was accepted. A committed Finalize
    #   therefore has exactly one baseline row and exactly one object — the failure
    #   mode this entry exists to prevent is "the page says frozen and the artifact
    #   is missing", and it is refused rather than recorded.
    #
    #   The residual, recorded rather than hidden: if the object lands and the ROW
    #   insert then raises, the transaction rolls back and the object is an orphan
    #   under a freshly minted handle. No row points at it, it can only happen on a
    #   `UNIQUE (quest_id)` race or storage loss, and the retry mints a new name.
    #
    #   FIRST WINS (§S4, D4). Briefings are plural (note §2.10), so Finalize runs
    #   again on the same quest: `write!` finds the row, writes no blob and no row,
    #   and the Finalize still stamps its own session. The promise is the skeleton
    #   the work was derived from; a post-build acceptance cannot retrospectively
    #   move it.
    #
    #   ABSENCE IS NAMED, NEVER FABRICATED (§S6, D5). `absence` answers the ladder in
    #   order — `not_finalized` (no accepted briefing), `pre_artifact` (accepted
    #   before the artifact existed), `missing_object` (a row whose object is gone) —
    #   each with a frozen sentence rendered verbatim by the page. Nothing is
    #   reconstructed for a quest that predates the artifact, and no absence path
    #   writes anything.
    #
    #   THE ADDRESS IS THE SEAM'S (§S3, I52 §AC3). `location` resolves through
    #   `BlobUploader.location_for(:baseline, …)` — the one place an address is
    #   written — and `artifact` reads at that resolved address. The row's
    #   `blob_key` is CHECK-law bookkeeping (`ck_report_baselines_blob_key`), never a
    #   second source of the address.
    #
    # THE SHA IS THE ARTIFACT'S (§S3): `Digest::SHA256.hexdigest(artifact)`, byte for
    # byte. This is deliberately different from `report_versions.body_sha256`, which
    # is the DRAFT body's digest at bind (pre-existing, `report_binding.rb:102`, out
    # of scope) — the baseline's whole file is one rendered document, so its column
    # can and must be that document's digest.
    class ReportBaseline
      # §S6's three absence sentences — FROZEN, rendered verbatim by the page (the
      # house law: the server says the words, the page detects nothing). Each names
      # what is true and, where it is a state a later arc can change, who owns that.
      NOT_FINALIZED = "no baseline — this quest has not been finalized; the promise is written " \
                      "the moment Finalize accepts the skeleton"
      PRE_ARTIFACT = "no baseline — this quest was finalized before the artifact existed"
      MISSING_OBJECT = "the baseline record exists but its object is missing at %s — a Finalize " \
                       "that lands without its artifact is corruption, not a pre-entry quest"

      # §S10's comparison sentence. The identity is the CHAPTER TITLE, and the
      # sentence says so: a rename is not "a chapter changed", it is one retired and
      # one appeared, and a reader who is told the rule cannot misread the two lists.
      PROMISE_SENTENCE = "compared by chapter TITLE: a chapter added since Finalize is scope the " \
                         "promise did not include; a chapter that is gone was retired — a renamed " \
                         "chapter reads as one retired and one appeared. The promise is frozen; the " \
                         "map is not."

      # The Finalize refusal (§S4's failure law): the class, the storage error, and
      # what did NOT happen — so the operator reads a law, not a stack trace.
      WRITE_REFUSED = "the baseline artifact could not be written (%s: %s) — Finalize is refused; " \
                      "nothing was accepted and the skeleton is still in briefing"

      class << self
        # The ONE writer. Returns the new row, or nil when the quest already has its
        # promise (first wins). Raises `Kquest::Engine::Error` when the artifact cannot
        # be stored, which is how Finalize refuses rather than stamps a lie.
        def write!(conn, quest_id:, session_id:)
          existing = for_quest(conn, quest_id: quest_id)
          return nil if existing

          # THE READER DOES NOT MOVE (BRIEF §1, §6 L22): the promise is rendered from
          # the ONE payload, at the instant of acceptance — no section, address, θ or
          # count is re-derived here.
          outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)
          artifact = "#{Kquest::Queries::OutlineRegion.render(outline)}\n"
          sha = Digest::SHA256.hexdigest(artifact)
          user_id = conn[:sessions].where(id: session_id).get(:user_id)
          quest_handle = conn[:quests].where(id: quest_id).get(:handle)

          handle = Kquest::Identity.with_minted_handle(conn, relation: :report_baselines,
                                                             type: :baseline) do |name|
            # BLOB BEFORE ROW (§S4's ordering law). One address, from the seam.
            Kquest::BlobUploader.store(StringIO.new(artifact), kind: :baseline,
                                                               quest_handle: quest_handle,
                                                               baseline_handle: name)
            conn[:report_baselines].insert(
              id: name, user_id: user_id, quest_id: quest_id,
              blob_key: location(conn, id: name, quest_handle: quest_handle),
              sha256: sha, created_session_id: session_id
            )
            name
          end

          conn[:report_baselines].where(id: handle).first
        rescue Kquest::Engine::Error
          # A malformed request (no quest handle, no session user) is already a
          # teaching refusal; only the storage/row path needs the ordering sentence.
          raise
        rescue StandardError => e
          raise Kquest::Engine::Error, format(WRITE_REFUSED, e.class, e.message)
        end

        # The row that names the promise, or nil. One read, by the unique key.
        def for_quest(conn, quest_id:)
          conn[:report_baselines].where(quest_id: quest_id).first
        end

        # The address — resolved through the ONE writer of an address
        # (`BlobUploader.location_for`), never re-spelled and never read back out of
        # the row's own copy of it.
        def location(conn, id:, quest_handle: nil)
          quest_handle ||= conn[:quests]
                           .where(id: conn[:report_baselines].where(id: id).get(:quest_id))
                           .get(:handle)
          Kquest::BlobUploader.location_for(:baseline, quest_handle: quest_handle,
                                                      baseline_handle: id)
        end

        # The stored markdown, UTF-8-tagged — `Pipeline::ReadReport`'s posture one
        # table over: a report-body sibling, so the same 2026-11-30 shakedown law
        # applies (the store serves bytes as ASCII-8BIT; the retag is lossless because
        # every writer stores a UTF-8 Ruby string), and over bytes that are NOT valid
        # UTF-8 the read is LOUD rather than repaired in flight. A missing object
        # propagates as `Shrine::FileNotFound`: the caller names it (the absence
        # ladder) or the door 404s it.
        def artifact(conn, row)
          address = location(conn, id: row.fetch(:id))
          raw = Kquest::BlobUploader.uploaded_file(
            JSON.generate({"id" => address, "storage" => "store"})
          ).read
          text = raw.force_encoding(Encoding::UTF_8)
          unless text.valid_encoding?
            raise Kquest::Engine::Error,
                  "the baseline artifact #{address} is not valid UTF-8 — a baseline is the " \
                  "rendered region by construction (a UTF-8 Ruby string); refusing to read " \
                  "over invalid bytes (the bytes are the record)"
          end
          text
        end

        # The promise as its own payload, read FROM THE ARTIFACT — nil when the object
        # carries no region (which a baseline never does: its whole file is one).
        def outline(conn, row)
          Kquest::Queries::OutlineRegion.parse(artifact(conn, row))
        end

        # §S6's ladder, in order, each with its frozen sentence. nil when the promise
        # is present and readable; otherwise `{present: false, reason:, sentence:}`.
        # Writes nothing, always.
        def absence(conn, quest_id:)
          row = for_quest(conn, quest_id: quest_id)
          if row.nil?
            return {present: false, reason: "pre_artifact", sentence: PRE_ARTIFACT} \
              if Kquest::Queries::BriefingState.new(conn: conn).finalized?(quest_id: quest_id)

            return {present: false, reason: "not_finalized", sentence: NOT_FINALIZED}
          end

          begin
            artifact(conn, row)
            nil
          rescue Shrine::FileNotFound
            {present: false, reason: "missing_object",
             sentence: format(MISSING_OBJECT, location(conn, id: row.fetch(:id)))}
          end
        end

        # §S10's named difference. Both arguments are payloads of the ONE reader's
        # shape ({sections: […]}) — the promise's read from its artifact, the live one
        # from the tree — and the comparison is by CHAPTER TITLE, in document order.
        def promise_vs_now(promise:, live:)
          promised = chapter_titles(promise)
          now = chapter_titles(live)
          appeared = (now - promised).uniq
          retired = (promised - now).uniq
          {appeared: appeared, retired: retired,
           identical: appeared.empty? && retired.empty?,
           sentence: PROMISE_SENTENCE}
        end

        private

        # The chapter sections' titles, document order — a chapter is level 1 and
        # `kind` "chapter"; a question section's title is a need and is not scope's
        # name (the promise compares SCOPES).
        def chapter_titles(payload)
          sections = payload.is_a?(Hash) ? payload[:sections] || payload["sections"] : nil
          Array(sections).select { |s| (s[:kind] || s["kind"]) == "chapter" }
                         .map { |s| s[:title] || s["title"] }
        end
      end
    end
  end
end

# frozen_string_literal: true

require "digest"
require "stringio"

module Kquest
  module Tools
    # Structured sectioned authoring (I05 §2 / I02 §7) on the session's DRAFT
    # version: a section key plus a body with inline citation ordinals `[^n]`
    # only (the model never transcribes hashes); bodies ride the `:report`
    # blob kind with `body_sha256` pinned. Bound (standing) versions are
    # frozen — a rework is a NEW draft version.
    class ReportDraft < Base
      tool_name "report_draft"

      parameters do
        {"type" => "object",
         "properties" => {
           "version" => {"type" => "string",
                         "description" => "\"draft\" (this session's draft) or the draft's sequence number " \
                                          "(\"2\"); an explicit version must name THIS session's unbound draft " \
                                          "or a bound version (refused — bound versions never change)"},
           "section" => {"type" => "string",
                         "description" => "the section the report's shape names (e.g. \"findings\"); sections " \
                                          "accumulate on the draft"},
           "body" => {"type" => "string",
                      "description" => "the section's markdown body, ≤ 20,000 chars per call — inline " \
                                       "citation ordinals [^n] only (never transcribe hashes); " \
                                       "synthesis-phase sessions only"}
         },
         "required" => %w[section body]}
      end

      def mutates? = true

      def execute(**args)
        # An EXPLICIT target that is already bound refuses (the frozen class):
        # bound versions never change — a rework is a NEW draft version. The
        # label is the house vocabulary — `draft`, `v1`, `1` (I05 DR-14: the
        # stage-2 live observation's two NoMethodErrors — "v1".to_i is 0, so
        # a bound v1 was never found and a fresh session crashed on the nil
        # draft). An explicit version is never CREATED: it must name a bound
        # version (refused frozen) or THIS session's unbound draft by its
        # sequence number — anything else has no writable version by that
        # name and is refused before any write (L5).
        seq = args[:version] && args[:version] != "draft" ? version_seq(args[:version]) : nil
        if seq
          target = conn[:report_versions].where(quest_id: quest_id, version_seq: seq).first
          refuse_bound(target[:version_seq].to_s) if target&.fetch(:standing)
        end

        version = draft_version(create: !args.key?(:version) || args[:version] == "draft")
        version = nil if version && seq && version[:version_seq] != seq
        refuse_bound(version[:version_seq].to_s) if version&.fetch(:standing)
        unless version
          refuse("report_draft", "version-not-draft", version: args[:version].to_s)
        end

        body = args[:body].to_s
        cap = cfg("tools.cap_report_section_chars")
        if body.length > cap
          refuse("report_draft", "section-too-large", cap: "capped at #{cap} chars")
        end

        # Sections accumulate on the draft's body blob: existing body + the
        # new section (a markdown section keyed by its section path).
        existing = read_body(version)
        merged = existing.empty? ? section_text(args[:section], body) : "#{existing}\n#{section_text(args[:section], body)}"
        sha = Digest::SHA256.hexdigest(merged)
        Kquest::BlobUploader.store(StringIO.new(merged), kind: :report,
                                                          quest_handle: quest_handle,
                                                          report_handle: version.fetch(:id),
                                                          version_seq: version.fetch(:version_seq))
        conn[:report_versions].where(id: version.fetch(:id)).update(body_sha256: sha)
        _ = existing

        "section #{args[:section]} written (#{body.length} chars, body_sha256 #{sha[0, 12]}…)"
      end

      private

      def section_text(section, body)
        "\n## #{section}\n#{body}"
      end

      # The session's DRAFT version (the version chain per I02 §7): the
      # unbound version this session created, else a new one.
      def draft_version(create:)
        row = conn[:report_versions]
              .where(quest_id: quest_id, created_session_id: session.fetch(:id))
              .where(bound_at: nil)
              .order(Sequel.desc(:version_seq)).first
        return row if row
        return nil unless create

        # The I17 MINOR (I20 Part 6): a non-synthesis BINDING phase would hit
        # fk_report_versions_phase (composite → phases.kind) as a 500 — the
        # precondition is taught AT THE TOOL, before ANY write (L5).
        phase = conn[:phases].where(id: phase_id).first
        if phase && phase.fetch(:kind) != "synthesis"
          refuse("report_draft", "phase-not-synthesis",
                 phase: "#{phase.fetch(:kind)}(#{phase.fetch(:round_no)}/" \
                        "#{phase.fetch(:attempt_no)})")
        end

        # The version_seq allocation rides the per-quest ALLOCATION lock
        # (the max+1 raced across concurrent report_draft calls in a batch
        # — the loser blows the version unique index raw).
        with_quest_allocation_lock do
          seq = (conn[:report_versions].where(quest_id: quest_id).max(:version_seq) || 0) + 1
          fingerprint = conn[:v_quest_graph_fingerprint].where(quest_id: quest_id).get(:graph_fingerprint)
          parent = quest_handle
          # THE REPORT'S IDENTITY IS MINTED HERE (I52 `report-identity` §S5.1).
          # The id IS the handle (`report-<b58:10>`, CHECKed and COLLATE "C"),
          # and the body address is `BlobUploader.location_for`'s — never a
          # hand-built `reports/…` string (§AC3: the seam is the only writer).
          # The retry loop is the name-collision law, not a blanket retry: it
          # re-mints only on the id/pkey index and re-raises anything else.
          handle = Kquest::Identity.with_minted_handle(conn, relation: :report_versions,
                                                              type: :report) do |h|
            conn[:report_versions].insert(
              id: h,
              user_id: user_id, quest_id: quest_id, version_seq: seq,
              synthesis_phase_id: phase_id, created_session_id: session.fetch(:id),
              model: session.fetch(:model),
              body_blob_key: Kquest::BlobUploader.location_for(
                :report, quest_handle: parent, report_handle: h, version_seq: seq
              ),
              body_sha256: Digest::SHA256.hexdigest(""),
              quest_fingerprint: fingerprint
            )
            h
          end
          conn[:report_versions].where(id: handle).first
        end
      end

      # The parent's handle, read once per write: the address needs it and the
      # version row carries only the quest's uuid (§G4 D7).
      def quest_handle
        conn[:quests].where(id: quest_id).get(:handle)
      end

      def refuse_bound(version)
        refuse("report_draft", "version-frozen", version: "version #{version}")
      end

      # The house labels: `v1` or `1` → sequence 1; nil for anything else.
      def version_seq(label)
        label.to_s.strip.match(/\Av?(\d+)\z/) && $1.to_i
      end

      def read_body(version)
        # The ONE canonical report-body read — Kquest::Pipeline::ReadReport
        # (the snapshot reader's sibling): UTF-8 at the seam, loud over
        # invalid bytes, missing blob propagates. The ONLY class this tool
        # swallows is Shrine::FileNotFound → "" — the FIRST-WRITE case (no
        # blob yet); every other read failure propagates out of execute
        # (never "", never a success line).
        Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version.fetch(:id))
      rescue Shrine::FileNotFound
        ""
      end
    end
  end
end

# frozen_string_literal: true

module Kquest
  module Tools
    # The deterministic finalization pass (I05 §2 / I02 §9, transcribed):
    # builds the citation index, extracts inline `[^n]`, binds each to a
    # report_citations row, renders the footnote block, scans the body for
    # transcribed hashes, flips the standing pointer — all in ONE
    # transaction (the harness's audit transaction); same body + corpus +
    # manifest = same output byte-for-byte.
    class ReportBind < Base
      tool_name "report_bind"

      parameters do
        {"type" => "object",
         "properties" => {"version" => {"type" => "string"}},
         "required" => []}
      end

      def mutates? = true

      # The %{corpus} slot of the two ordinal refusals: the staged count.
      # NON-EMPTY is the landed shape byte-for-byte ("holds N sources
      # (ordinals 1..N)" — the one-source plural included: the declared
      # amendment law freezes every non-place slot; the plural is a backlog
      # item). ZERO names the cause and the next step — an empty corpus is
      # WHY nothing resolves; the landed "ordinals 1..0" pointed at a range
      # that did not exist (I02 DR-19, I05 DR-15). It sits ABOVE execute so
      # everything from the binding writes to the end of the file stays
      # byte-identical to the base (the I23 tail pin).
      private def corpus_locate(size)
        return "holds #{size} sources (ordinals 1..#{size})" if size.positive?

        "holds 0 sources (none staged in this quest yet — stage or fetch a source before citing)"
      end

      def execute(**_args)
        version = conn[:report_versions]
                  .where(quest_id: quest_id, created_session_id: session.fetch(:id))
                  .where(bound_at: nil).order(Sequel.desc(:version_seq)).first
        raise ArgumentError, "report_bind: no draft version to bind" unless version

        body = read_body(version)

        # The model never transcribes hashes (I02 §9's own law) — the hash
        # scan runs BEFORE any binding writes.
        if body.match?(Kquest::Queries::ReportBinding::HASH_TOKEN)
          refuse("report_bind", "hash-transcription")
        end

        binder = Kquest::Queries::ReportBinding.new(conn: conn)
        index = binder.citation_index(user_id: user_id, quest_id: quest_id)
        manifest = binder.import_manifest(version)

        # A graph ALIAS in citation position ([^E37], [^K12], [^C3]) is a
        # marker the pass cannot bind — the numeric grammar would SKIP it
        # and the numeric tokens would bind standing beside it. Never-silent
        # (R-027; I02 DR-19): refused BEFORE the pass, in the class that
        # says what is true — the marker does not resolve. The hash scan
        # above stays first (its own law).
        if (alias_id = Kquest::Queries::ReportBinding.alias_marker(body))
          refuse("report_bind", "ordinal-unbound",
                 ordinal: "[^#{alias_id}]",
                 section: Kquest::Queries::ReportBinding.located(body, "[^#{alias_id}]"),
                 corpus: corpus_locate(index.size),
                 imports: "holds #{manifest.size} more")
        end

        begin
          result = binder.bind(user_id: user_id, quest_id: quest_id, version_row: version, body: body)
        rescue Kquest::Engine::Error => e
          if e.message.start_with?("citation [^") && e.message.match?(/\[\^(\d+)\]/)
            ordinal = e.message.match(/\[\^(\d+)\]/)[1].to_i
            # An unmarked OUT-OF-CORPUS citation: the ordinal names a source
            # the user's tenancy stages in ANOTHER quest — the import
            # manifest (tooling-minted) is the only legal route. The
            # heuristic's PREMISE (I02 DR-19): this quest's own index is
            # NON-EMPTY. Against an empty index every ordinal is "outside",
            # the user's other quests make the test trivially true, and the
            # refusal came back mislabeled IMPORT-UNMARKED with neither the
            # section nor the cause — two fresh quests' syntheses died on
            # it. Empty corpus → the honest class below.
            outside = index.size.positive? && ordinal > index.size &&
                      manifest.find { |m| m[:ordinal] == ordinal }.nil? &&
                      conn[:quest_sources].join(:sources, Sequel[:sources][:id] => Sequel[:quest_sources][:source_id])
                                          .where(Sequel[:sources][:user_id] => user_id)
                                          .exclude(Sequel[:quest_sources][:quest_id] => quest_id).count.positive?
            located = Kquest::Queries::ReportBinding.located(body, "[^#{ordinal}]")
            if outside
              refuse("report_bind", "import-unmarked", ordinal: "[^#{ordinal}]", section: located)
            end
            refuse("report_bind", "ordinal-unbound",
                   ordinal: "[^#{ordinal}]", section: located,
                   corpus: corpus_locate(index.size),
                   imports: "holds #{manifest.size} more")
          end
          raise
        end

        # The binding rows + the standing flip ride the harness's ONE
        # transaction (re-runs append nothing — uq per version).
        result[:citations].each do |c|
          next if conn[:report_citations].where(report_version_id: version[:id],
                                                ordinal: c[:ordinal]).first

          # ON CONFLICT ON CONSTRAINT uq_report_citations_ordinal DO NOTHING
          # (I09): a same-batch racing re-bind of the SAME draft version
          # degrades from a raw unique blow to idempotent-legal — the
          # deterministic binder produces the same ordinals from the same
          # body + corpus, so the loser's DO NOTHING drops nothing real and
          # the standing flip below updates the same row; both calls succeed
          # with identical results. The per-ordinal pre-check above keeps
          # single-threaded behavior byte-identical. Residue (documented, no
          # code change): the partial one-standing unique index stays raw —
          # racing binds of TWO DIFFERENT draft versions have no refusal
          # class (the harness's generic arm remains the backstop).
          conn[:report_citations].insert_conflict(constraint: :uq_report_citations_ordinal).insert(
            user_id: user_id, quest_id: quest_id, report_version_id: version.fetch(:id),
            ordinal: c[:ordinal],
            source_id: c[:imported] ? nil : c[:source_id],
            imported: c[:imported], import_source_quest_id: c[:import_source_quest_id],
            imported_source_id: c[:imported] ? c[:source_id] : nil
          )
        end

        # The footnote block rides the body blob (deterministic render).
        #
        # THE FROZEN OUTLINE (I55 `frozen-artifact` §S5): the artifact carries the
        # outline the version was written against, in the machine region at its head,
        # rendered from the ONE reader's payload (`Kquest::Queries::ContractedOutline`
        # — this line consumes it and re-derives no section, address, θ or count).
        #
        # ORDER IS THE LAW HERE, not style: the region is composed AFTER
        # `binder.bind(body:)` and after the hash scan and the alias refusal, over the
        # DRAFT body — so the ordinal scan (`ORDINAL_TOKEN`) and the hash scan never
        # see it. A question need that happens to contain `[^1]` or `kb:src:abc` rides
        # inside the frozen document as text: it mints no `report_citations` row and
        # trips no refusal. And because `report_draft` only ever APPENDS its sections,
        # a head-inserted region can never be overwritten by a later draft write.
        outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)
        region = Kquest::Queries::OutlineRegion.render(outline)
        bound_body = "#{region}\n#{body}\n\n#{result[:footnote_block]}"
        # The address comes from the ONE writer (I52 §AC3); the three facts are
        # the parent's handle, the object's own, and the version sequence.
        Kquest::BlobUploader.store(StringIO.new(bound_body), kind: :report,
                                                             quest_handle: quest_handle,
                                                             report_handle: version.fetch(:id),
                                                             version_seq: version.fetch(:version_seq))

        now = Time.now
        conn[:report_versions].where(id: version.fetch(:id)).update(
          standing: true, bound_at: now,
          binding_pass: result[:footnote_block].empty? ? "empty" : "i02-9/i14",
          body_sha256: result[:body_sha256]
        )

        "report_bind: version #{version.fetch(:version_seq)} bound — " \
          "citations=#{result[:citations].size} ordinals dense footnote block rendered standing=true"
      end

      private

      def read_body(version)
        # The ONE canonical report-body read — Kquest::Pipeline::ReadReport
        # (invalid bytes raise there too). Loud by construction — nothing is
        # swallowed here: a draft version row implies a stored body (same
        # transaction), so a missing blob at bind is corruption and must be
        # LOUD — never an EMPTY report bound standing (the silent wipe's
        # cousin at the bind seam).
        Kquest::Pipeline::ReadReport.call(conn: conn, report_version_id: version.fetch(:id))
      end

      # The parent's handle, read once per write (§G4 D7: a version row carries
      # only the quest's uuid, and the address needs the parent's name).
      def quest_handle
        conn[:quests].where(id: quest_id).get(:handle)
      end
    end
  end
end

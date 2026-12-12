# frozen_string_literal: true

require_relative "../../../lib/kquest/queries/claim_grade"
require_relative "../../../lib/kquest/queries/contracted_outline"
require_relative "../../../lib/kquest/queries/frozen_outline"
require_relative "../../../lib/kquest/queries/report_baseline"
require_relative "../../../lib/kquest/queries/report_frame"
require_relative "../../../lib/kquest/queries/surprise_sample"
require_relative "../../../lib/kquest/ui/claim_grades"

module Reports
  module Actions
    # GET /quests/:quest_id/report — the REPORT VIEW (I08 §4 row 5 / I16
    # Part 7): the version chain (capped), the standing body's citation map
    # (ordinals → URNs through the landed ReportBinding machinery, read-only),
    # the STALENESS BANNER (pinned ≠ live fingerprint, per tw_fingerprint_drift's
    # shape — DETECTED, not prevented), and the arc's stop markers in synthesis
    # provenance (CUT AT MASS / DRAINED / STOPPED-LOUD — distinguishable
    # forever, I06 §5 item 4). Draft/bind/flip are I17's session-bearing
    # writes. ONE action of our own here: the body-blob download (ReportBody).
    #
    # The VIEW (quest restructure stage 2, I22 `report-view`; parent plan
    # §9): the report as a grade view BESIDE the prose report — the
    # quest-wide grade distribution, the per-chapter grade counts, and the
    # surprise sample (K36's confirmability check) with each sampled
    # claim's warrant spans. Computed from the graph at the instant of the
    # read (Kquest::Queries::ClaimGrade / SurpriseSample — the ONE readers;
    # nothing stored), so it renders for a quest at ANY state — a quest
    # with no report version opens on the view (the server declares the
    # default tab; the page never detects it). Additive: the landed props
    # ride unchanged.
    #
    # THE FROZEN ARTIFACTS (I55 `frozen-artifact`; Spec §S6/§S10). Two additions,
    # both additive, and BOTH read-only:
    #
    #   `?version=N` — the per-version Outline tab. The version row goes to
    #   `Kquest::Queries::FrozenOutline`, which reads the outline FROM THAT VERSION'S
    #   ARTIFACT and makes no tree read at all. No param keeps the landed behaviour:
    #   the live outline from the ONE reader. A non-integer or an unknown sequence is
    #   a 404 BEFORE any prop is assembled — existence is never leaked (§S10).
    #
    #   `baseline:` / `promise:` — the quest's PROMISE (the accepted skeleton as it
    #   stood at Finalize, §2.7) and the NAMED difference between it and the live
    #   outline. `baseline` is always declared, carrying either the row's identity and
    #   its download door or one of the three frozen absence sentences; `promise` is
    #   nil when there is no promise (the page renders the absence, never an empty
    #   comparison).
    #
    #   `frame:` (I65-R16) — the STANDING version's honesty-frame region, sliced
    #   from its own artifact (`Kquest::Queries::ReportFrame`; the markers never
    #   travel to the page), nil when no version stands.
    #
    # Every new prop is OPTIONAL on the page, so the three landed Show tests compose
    # unchanged.
    class ReportShow < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        return halt_not_found(res) unless Kquest::Ui::Visibility.visible_quest?(
          conn, user_id: user.id, quest_id: quest_id
        )

        # `?version=N` — the version whose ARTIFACT this page reads. An unknown or
        # malformed sequence is the door's 404 before a single prop is assembled.
        version = requested_version(req, quest_id)
        return halt_not_found(res) if version == :not_found

        render_inertia(req, res, "Reports/Show", props: props(user, quest_id, version: version))
      end

      private

      def conn = gateway.connection

      # The version `?version=N` names: nil when the param is absent, `:not_found`
      # when it names something this quest does not have.
      def requested_version(req, quest_id)
        raw = req.params[:version]
        return nil if raw.nil?

        seq = begin
          Integer(raw.to_s, 10)
        rescue ArgumentError, TypeError
          return :not_found
        end
        conn[:report_versions].where(quest_id: quest_id, version_seq: seq).first || :not_found
      end

      def props(user, quest_id, version: nil)
        parent_handle = quest_handle(quest_id)
        listing = Kquest::Ui::CappedListing.call(
          conn, conn[:report_versions].where(quest_id: quest_id),
          surface: "reports", user_id: user.id, quest_id: quest_id,
          order: [Sequel.desc(:version_seq), :id]
        )
        raw_rows = listing[:rows]
        standing = raw_rows.find { |r| r.fetch(:standing) } || raw_rows.first
        # EVERY row carries its own server-built URLs (§G6: `CappedListing` returns
        # raw rows, while the landed page reads `v.body_url` on every one of them).
        versions = listing.merge(rows: raw_rows.map { |r| row_props(r, parent_handle) })
        live = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)
        baseline = baseline_prop(quest_id, parent_handle)

        {
          versions: versions,
          standing: standing && standing_props(standing, parent_handle),
          citations: citations(user, quest_id, standing),
          binding_index: binding(user, quest_id, standing),
          staleness: staleness(quest_id, standing),
          stop_markers: stop_markers(quest_id),
          view: grade_view(quest_id, has_report: !raw_rows.empty?),
          # The DOCUMENT (I49 `contracted-outline`; BRIEF §3, §6 L22): the
          # quest's contracted outline from the ONE reader — the same value
          # the other page hands its page. Nothing here derives an address, a
          # θ, a partition or a count.
          outline: live,
          # THE FROZEN PAIR (I55 §S6/§S10): the promise is always declared (its absence
          # is a sentence, not a missing key); a version's frozen outline only when one
          # was asked for.
          baseline: baseline,
          bound_outline: version.is_a?(Hash) ? Kquest::Queries::FrozenOutline.for_version(
            conn: conn, version: version
          ) : nil,
          # THE FRAME (I65-R16): the STANDING version's honesty-frame REGION, read
          # from its own artifact by the one reader — the bytes between the frame
          # renderer's markers, EXCLUSIVE, the markers never travelling to the
          # page (the app's one markdown law renders an HTML comment as escaped
          # text). Nil when no version stands; a version that stands but carries
          # no frame reads the reader's named absence. It slices; it derives
          # nothing.
          frame: standing && Kquest::Queries::ReportFrame.for_version(conn: conn, version: standing),
          promise: promise_prop(quest_id, live, baseline)
        }
      end

      # One version row with the three links the page reads: the composed `kq:` URI
      # (rendered at the UI boundary from the parent chain — the stored value stays the
      # component, I52 §S5.4), the body download, and `outline as bound`.
      def row_props(version, parent_handle)
        version.merge(
          uri: Kquest::Identity.uri(parent_handle, version.fetch(:id)),
          body_url: body_url(version),
          outline_url: "/quests/#{version.fetch(:quest_id)}/report?version=#{version.fetch(:version_seq)}"
        )
      end

      # THE PROMISE (§S6/§S10). Present: the row's identity, its composed URI and its
      # download door. Absent: the ladder's reason and its FROZEN sentence — never a
      # fabricated baseline, and never an empty comparison object.
      def baseline_prop(quest_id, parent_handle)
        row = Kquest::Queries::ReportBaseline.for_quest(conn, quest_id: quest_id)
        absence = Kquest::Queries::ReportBaseline.absence(conn, quest_id: quest_id)
        if row.nil? || absence
          return {present: false, reason: absence.fetch(:reason),
                  sentence: absence.fetch(:sentence), id: nil, uri: nil,
                  download_url: nil, created_at: nil}
        end

        {present: true, reason: nil, sentence: nil, id: row.fetch(:id),
         uri: Kquest::Identity.uri(parent_handle, row.fetch(:id)),
         download_url: "/quests/#{quest_id}/report/baseline",
         created_at: row.fetch(:created_at)}
      end

      # THE NAMED DIFFERENCE (§S10/AC8): the promise read FROM ITS ARTIFACT against the
      # live outline, compared by CHAPTER TITLE, server-side. Nil when there is no
      # promise — the page renders the absence sentence and never an empty comparison.
      def promise_prop(quest_id, live, baseline)
        return nil unless baseline.fetch(:present)

        row = Kquest::Queries::ReportBaseline.for_quest(conn, quest_id: quest_id)
        promise = Kquest::Queries::ReportBaseline.outline(conn, row)
        return nil if promise.nil?

        Kquest::Queries::ReportBaseline.promise_vs_now(promise: promise, live: live)
      end

      # The grade view's props: the vocabulary (the server's words — the page
      # renders what is declared), the voice, the quest-wide totals, the
      # per-chapter sample (each chapter carrying its grade counts, so the
      # view is one coherent surface), and the default tab — the prose
      # report when a version exists, the view when none does.
      def grade_view(quest_id, has_report:)
        grades = Kquest::Queries::ClaimGrade.new(conn: conn)
        rows = grades.rows(quest_id: quest_id)
        chapters = Kquest::Queries::SurpriseSample.new(conn: conn).sample(quest_id: quest_id, rows: rows)
        by_chapter = grades.by_chapter(quest_id: quest_id, rows: rows)
        {
          vocabulary: Kquest::Ui::ClaimGrades.props,
          voice: Kquest::Ui::ClaimGrades::VOICE,
          totals: grades.distribution(quest_id: quest_id, rows: rows),
          claims: rows.size,
          chapters: chapters.map { |ch| ch.merge(grades: by_chapter.fetch(ch[:id], Kquest::Queries::ClaimGrade::EMPTY)) },
          default_tab: has_report ? "report" : "view"
        }
      end

      # `id` keeps its name and is now the HANDLE, by design: the row's primary
      # key IS its `kq:` component (§AC1 — two identities forever is the thing
      # this entry kills). `uri` is the COMPOSED form, rendered here at the UI
      # boundary from the parent chain — the stored value stays the component, and
      # nothing derives it twice (I52 `report-identity` §S5.4).
      def standing_props(version, parent_handle)
        {
          id: version.fetch(:id), version_seq: version.fetch(:version_seq),
          standing: version.fetch(:standing), bound_at: version.fetch(:bound_at),
          binding_pass: version.fetch(:binding_pass), model: version.fetch(:model),
          quest_fingerprint: version.fetch(:quest_fingerprint),
          uri: Kquest::Identity.uri(parent_handle, version.fetch(:id)),
          body_url: body_url(version)
        }
      end

      # The parent's handle, read once per page (§G4 D7).
      def quest_handle(quest_id)
        conn[:quests].where(id: quest_id).get(:handle)
      end

      def body_url(version)
        "/quests/#{version.fetch(:quest_id)}/report/versions/#{version.fetch(:version_seq)}/body"
      end

      # The ordinals → URN citation map for the standing version (read-only
      # over report_citations).
      def citations(user, quest_id, standing)
        return [] unless standing

        conn[:report_citations].where(report_version_id: standing.fetch(:id))
                               .order(Sequel.asc(:ordinal), :id).to_a
      end

      # The binding-pass manifest through the LANDED ReportBinding machinery
      # (never re-derived): the citation index (the ordinal space) + the import
      # manifest of the standing version.
      def binding(user, quest_id, standing)
        binding_query = Kquest::Queries::ReportBinding.new(conn: conn)
        {
          citation_index: binding_query.citation_index(user_id: user.id, quest_id: quest_id),
          import_manifest: standing ? binding_query.import_manifest(standing) : []
        }
      end

      # The STALENESS banner (tw_fingerprint_drift's shape, DETECTED-not-
      # prevented): the standing version's PINNED fingerprint vs the quest's
      # live fingerprint (v_quest_graph_fingerprint).
      def staleness(quest_id, standing)
        live = conn[:v_quest_graph_fingerprint].where(quest_id: quest_id)
                                               .get(:graph_fingerprint)
        pinned = standing && standing.fetch(:quest_fingerprint)
        {stale: !pinned.nil? && pinned != live, pinned_fingerprint: pinned,
         live_fingerprint: live}
      end

      # The arc's stop markers in synthesis provenance (I06 §5 item 4): the
      # phases' result "stop" keys — the SAME durable shape
      # Kquest::Orchestrator::PhaseContract#carried_stop_markers reads (the
      # jsonb→ruby typing varies by extension load order across connections,
      # so the text form is the honest constant, same as the contract's own
      # read).
      def stop_markers(quest_id)
        conn[:phases].where(quest_id: quest_id).exclude(result: nil).order(:created_at)
                     .select(Sequel.lit("result::text AS result_text")).to_a
                     .filter_map do |row|
          stop = parse_marker(row.fetch(:result_text))
          next unless stop

          {rule_id: stop["rule_id"], phase_no: stop["phase_no"],
           phase_kind: stop["phase_kind"], reason: stop["reason"], route: stop["route"]}
        end
      end

      def parse_marker(text)
        JSON.parse(text.to_s)["stop"]
      rescue JSON::ParserError, TypeError
        nil
      end
    end
  end
end

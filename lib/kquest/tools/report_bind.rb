# frozen_string_literal: true

require "digest"
require "stringio"

module Kquest
  module Tools
    # THE MECHANICAL BINDING GATE (I61 `section-drafts`; BRIEF §6 L11, L21,
    # L22; θ note §8.7): the bind composes the bound body from the
    # DELIVERABLES only — every placed section with a non-empty deliverable
    # and no bound version, in OUTLINE ORDER (a chapter before its sections,
    # pre-order) — plus the frozen outline region, plus the footnote block.
    # The working container NEVER binds (R8: provenance, not prose), absent
    # sections are absent, never stubbed (D6).
    #
    # VERSIONS ARE MINTED HERE (R4): no unbound draft-version rows exist any
    # more — the mint (seq, handle, blob key, fingerprint) rides
    # `with_quest_allocation_lock` exactly as the landed draft-version mint
    # did. `version=` is a NO-OP COERCION: accepted (the landed canonical
    # `{"version": "draft"}` keeps working), the reply names the MINTED
    # version.
    #
    # THE CITATION PASS RUNS OVER THE DELIVERABLES JOINED IN COMPOSITION
    # ORDER (D7), never over the composed artifact: a title containing `[^1]`
    # mints nothing and refuses nothing; the `%{section}` slot names the
    # FIRST deliverable (outline order) that carries the token.
    #
    # THE REFUSALS, IN ORDER (D9): phase guard → `NOTHING-TO-BIND` (no
    # unbound deliverable — R5, the frozen teaching refusal that supersedes
    # the raw ArgumentError) → `VERSION-STANDING` (in front of the one-
    # standing unique index — R6; D41's pointer untouched) → hash → alias →
    # the pass. The unplaced count is a SIGNAL in the reply, never a block
    # (R3c/L15).
    #
    # THE RACING LAW: the pre-lock checks above are the fast path only — the
    # RE-CHECK of "anything unbound?" and "a version standing?" runs INSIDE
    # `with_quest_allocation_lock`, NOTHING-TO-BIND before VERSION-STANDING
    # (the ruling's precedence: the racing loser and the completed-bind
    # re-bind read NOTHING-TO-BIND), and a residual
    # `Sequel::UniqueConstraintViolation` maps ONLY to the frozen
    # VERSION-STANDING text — never a raw class in the reply or the audit.
    # THE MARKING LAW (D4 — a revision written after the bind's read stays
    # UNBOUND and a later bind carries it): the marking UPDATE carries the
    # COMPOSED revision per row, so a revise that committed between the
    # compose and the marking is never marked bound with an artifact that
    # does not carry its text — the reply names what it left unbound (never
    # a silent drop, never a refusal).
    class ReportBind < Base
      tool_name "report_bind"

      parameters do
        {"type" => "object",
         "properties" => {"version" => {"type" => "string",
                                        "description" => "accepted and ignored: report_bind mints the " \
                                                         "next version"}},
         "required" => []}
      end

      def mutates? = true

      # The %{corpus} slot of the two ordinal refusals: the staged count.
      # NON-EMPTY is the landed shape byte-for-byte ("holds N sources
      # (ordinals 1..N)" — the one-source plural included: the declared
      # amendment law freezes every non-place slot; the plural is a backlog
      # item). ZERO names the cause and the next step — an empty corpus is
      # WHY nothing resolves; the landed "ordinals 1..0" pointed at a range
      # that did not exist (I02 DR-19, I05 DR-15).
      private def corpus_locate(size)
        return "holds #{size} sources (ordinals 1..#{size})" if size.positive?

        "holds 0 sources (none staged in this quest yet — stage or fetch a source before citing)"
      end

      def execute(**_args)
        # (1) The phase guard — a version's synthesis_phase_id is pinned to a
        # kind-synthesis phase (fk_report_versions_phase), so the MINT needs
        # its own guard: the landed home (draft_version) is gone with R4.
        phase = conn[:phases].where(id: phase_id).first
        if phase && phase.fetch(:kind) != "synthesis"
          refuse("report_bind", "phase-not-synthesis",
                 phase: "#{phase.fetch(:kind)}(#{phase.fetch(:round_no)}/" \
                        "#{phase.fetch(:attempt_no)})")
        end

        # (2) The unbound set: the ONE reader's placed rows with a non-empty
        # deliverable and no bound version, in OUTLINE ORDER. Unplaced and
        # orphaned rows are never in it (R3: they persist, they are counted,
        # they never bind).
        reader = Kquest::Queries::SectionDrafts.new(conn: conn)
                 .call(quest_id: quest_id, user_id: user_id)
        unbound = unbound_cells(reader)
        if unbound.empty?
          # I65 §S2.5 — NOTHING-ACCEPTED is checked BEFORE nothing-to-bind
          # when drafted-unaccepted sections stand (the accepted set is what
          # binds); nothing-to-bind stays FIRST when nothing is drafted at
          # all (the landed teaching unchanged).
          drafted_stand = reader[:sections].any? do |c|
            %w[drafted].include?(c[:state]) && c[:deliverable]
          end
          refuse("report_bind", "nothing-accepted") if drafted_stand
          refuse("report_bind", "nothing-to-bind")
        end

        # (3) A CURRENT standing version blocks the bind IN FRONT of the
        # unique index (R6) — the frozen teaching text byte-for-byte. A
        # STALE one (a row it marked has accepted_at IS NULL, or an accepted
        # placed section unbound) is superseded INSIDE the mint below.
        if (standing = conn[:report_versions].where(quest_id: quest_id, standing: true).first) &&
           !stale_standing_version?(standing)
          refuse("report_bind", "version-standing", version: "version #{standing.fetch(:version_seq)}")
        end

        # (3b — I65 §S2.5/AC10) THE FRAME: machine-written from the ONE
        # coverage payload, composed BEFORE the scans and NEVER scanned
        # (the outline region's law). The frontier heading and lines are
        # composed beside it (unplaced drafts named by count and key).
        coverage = Kquest::Queries::SectionCoverage.new(conn: conn)
                   .call(quest_id: quest_id, user_id: user_id)
        quest_row = conn[:quests].where(id: quest_id).first
        theta = Kquest::Queries::Theta.new(conn: conn).quest(quest_id: quest_id)
        frame = Kquest::Queries::HonestyFrame.render(
          coverage: coverage, topic: quest_row.fetch(:topic),
          quest_theta: theta.fetch(:theta), quest_stop: theta.fetch(:stop)
        )
        frontier_block = compose_frontier_block(coverage)

        # (4) The composed section body: ONE line per heading (D15 — a need
        # carrying a newline forges nothing), a chapter's heading renders iff
        # the chapter section is bound OR any descendant section is (D2),
        # blocks join with a blank line, the body begins and ends with one
        # newline. Sections not in the unbound set are ABSENT, never stubbed.
        draft_rows = draft_rows_for(unbound)
        sections_body = compose_sections_body(reader, unbound, draft_rows)

        # (5) The citation pass over the DELIVERABLES joined in composition
        # order — the hash scan, the alias scan, `binder.bind` (the SAME pass
        # the reader's `citations_resolve` runs), the landed two-way rescue.
        scan_body = unbound.filter_map { |cell| draft_rows[cell[:address]][:deliverable] }
                           .join("\n\n")
        binder = Kquest::Queries::ReportBinding.new(conn: conn)
        index = binder.citation_index(user_id: user_id, quest_id: quest_id)
        manifest = binder.import_manifest(nil, phase_id: phase_id)

        if scan_body.match?(Kquest::Queries::ReportBinding::HASH_TOKEN)
          refuse("report_bind", "hash-transcription")
        end

        if (alias_id = Kquest::Queries::ReportBinding.alias_marker(scan_body))
          refuse("report_bind", "ordinal-unbound",
                 ordinal: "[^#{alias_id}]",
                 section: locate_token(unbound, draft_rows, "[^#{alias_id}]"),
                 corpus: corpus_locate(index.size),
                 imports: "holds #{manifest.size} more")
        end

        begin
          result = binder.bind(user_id: user_id, quest_id: quest_id, version_row: nil,
                               phase_id: phase_id, body: scan_body)
        rescue Kquest::Engine::Error => e
          if e.message.start_with?("citation [^") && e.message.match?(/\[\^(\d+)\]/)
            ordinal = e.message.match(/\[\^(\d+)\]/)[1].to_i
            # An unmarked OUT-OF-CORPUS citation: the ordinal names a source
            # the user's tenancy stages in ANOTHER quest — the import
            # manifest (tooling-minted) is the only legal route. The
            # heuristic's PREMISE (I02 DR-19): this quest's own index is
            # NON-EMPTY. Empty corpus → the honest class below.
            outside = index.size.positive? && ordinal > index.size &&
                      manifest.find { |m| m[:ordinal] == ordinal }.nil? &&
                      conn[:quest_sources].join(:sources, Sequel[:sources][:id] => Sequel[:quest_sources][:source_id])
                                          .where(Sequel[:sources][:user_id] => user_id)
                                          .exclude(Sequel[:quest_sources][:quest_id] => quest_id).count.positive?
            located = locate_token(unbound, draft_rows, "[^#{ordinal}]")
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

        # (6) The mint, inside `with_quest_allocation_lock` (the max+1 race
        # is the I08 law). THE REPORT'S IDENTITY IS MINTED HERE (I52
        # `report-identity` §S5.1) — the id IS the handle; the retry loop is
        # the name-collision law, re-raising anything but the id/pkey index.
        # `body_sha256` is the composed section body's — the artifact's
        # MIDDLE, byte-for-byte (P12's invariant).
        region = nil
        version_seq = nil
        version_id = nil
        superseded_seq = nil
        begin
          with_quest_allocation_lock do
            # THE RE-CHECK, INSIDE THE LOCK (the racing law restored over REAL
            # binds): the xact-scope advisory lock releases only at the racing
            # sibling's COMMIT or ROLLBACK, so a holder of the lock reads the
            # sibling's SETTLED state — the loser's reading is made here, not
            # at the unlocked pre-checks above. PRECEDENCE (the ruling):
            # NOTHING-TO-BIND (nothing unbound — the racing loser's and the
            # completed-bind re-bind's reading, audited ok=false) is checked
            # BEFORE VERSION-STANDING (something unbound, but a version
            # stands — the revise-since-the-bind reading). The ONE reader is
            # re-run: it is the law of "anything unbound?", the binder never
            # does its own lookup.
            fresh = Kquest::Queries::SectionDrafts.new(conn: conn)
                     .call(quest_id: quest_id, user_id: user_id)
            if unbound_cells(fresh).empty?
              drafted_stand = fresh[:sections].any? do |c|
                %w[drafted].include?(c[:state]) && c[:deliverable]
              end
              refuse("report_bind", "nothing-accepted") if drafted_stand
              refuse("report_bind", "nothing-to-bind")
            end

            # THE STANDING LAW (R6): a CURRENT standing version refuses the
            # frozen line byte-for-byte; a STALE one is superseded HERE —
            # the flip's one-transaction law inside the mint — and the reply
            # names it (L13; the audit row carries it).
            if (standing = conn[:report_versions].where(quest_id: quest_id, standing: true).first)
              if stale_standing_version?(standing)
                superseded_seq = standing.fetch(:version_seq)
                conn[:report_versions].where(id: standing.fetch(:id)).update(standing: false)
              else
                refuse("report_bind", "version-standing",
                       version: "version #{standing.fetch(:version_seq)}")
              end
            end

            seq = (conn[:report_versions].where(quest_id: quest_id).max(:version_seq) || 0) + 1
            fingerprint = conn[:v_quest_graph_fingerprint].where(quest_id: quest_id).get(:graph_fingerprint)
            handle = Kquest::Identity.with_minted_handle(conn, relation: :report_versions,
                                                                type: :report) do |h|
              conn[:report_versions].insert(
                id: h,
                user_id: user_id, quest_id: quest_id, version_seq: seq,
                synthesis_phase_id: phase_id, created_session_id: session.fetch(:id),
                model: session.fetch(:model),
                body_blob_key: Kquest::BlobUploader.location_for(
                  :report, quest_handle: quest_handle, report_handle: h, version_seq: seq
                ),
                # P12's invariant: the version's body_sha256 is the composed
                # section body's — the artifact's MIDDLE, byte-for-byte (the
                # scan body's hash is the citation pass's own, never stored).
                body_sha256: Digest::SHA256.hexdigest(sections_body),
                quest_fingerprint: fingerprint
              )
              h
            end
            version_id = handle
            version_seq = seq

            # THE FROZEN OUTLINE (I55 `frozen-artifact` §S5): the region is
            # composed AFTER the scans, over the outline — the ordinal scan and
            # the hash scan never see it (ORDER IS THE LAW HERE).
            outline = Kquest::Queries::ContractedOutline.new(conn: conn).call(quest_id: quest_id)
            region = Kquest::Queries::OutlineRegion.render(outline)
            # THE ORDER IS THE ARTIFACT (§S2.5/AC10): the honesty frame,
            # the frozen outline region, the ACCEPTED set's body, the
            # labelled open frontier, the footnotes. The frame and the
            # frontier are never scanned (composed before the scans).
            bound_body = "#{frame}\n#{region}\n#{sections_body}\n\n#{frontier_block}" \
                         "\n\n#{result[:footnote_block]}"
            Kquest::BlobUploader.store(StringIO.new(bound_body), kind: :report,
                                                                 quest_handle: quest_handle,
                                                                 report_handle: handle,
                                                                 version_seq: seq)
          end

        # The binding rows + the standing flip ride the harness's ONE
        # transaction (re-runs append nothing — uq per version; the landed
        # loop byte-identical).
        result[:citations].each do |c|
          next if conn[:report_citations].where(report_version_id: version_id,
                                                ordinal: c[:ordinal]).first

          conn[:report_citations].insert_conflict(constraint: :uq_report_citations_ordinal).insert(
            user_id: user_id, quest_id: quest_id, report_version_id: version_id,
            ordinal: c[:ordinal],
            source_id: c[:imported] ? nil : c[:source_id],
            imported: c[:imported], import_source_quest_id: c[:import_source_quest_id],
            imported_source_id: c[:imported] ? c[:source_id] : nil
          )
        end

        now = Time.now
        # The flip rides its own savepoint (the repo idiom): a residual
        # one-standing violation rolls back to it, leaving the connection
        # clean for the rescue's reads below.
        conn.transaction(savepoint: true) do
          conn[:report_versions].where(id: version_id).update(
            standing: true, bound_at: now,
            binding_pass: result[:footnote_block].empty? ? "empty" : "i02-9/i14"
          )
        end
        # THE MARKING CARRIES THE COMPOSED REVISION PER ROW (D4's law): the
        # deliverables were read BEFORE the allocation lock, so a
        # `report_draft` revise that committed between the compose and this
        # UPDATE has moved the row to a NEWER revision. The conditional
        # UPDATE marks nothing on it — it stays `drafted` at its newer
        # revision in the reader and the NEXT bind carries it — while the
        # bound artifact stays exactly what was composed (the deliverables
        # the binder read). A row left unbound is never a silent drop: the
        # reply names it below (a signal in a SUCCESS reply, never a
        # refusal, never a new class).
        marked = []
        moved = []
        draft_rows.each do |address, row|
          changed = conn[:section_drafts]
                      .where(quest_id: quest_id, id: row[:id], revision: row[:revision])
                      .update(bound_version_id: version_id, updated_at: now)
          (changed.zero? ? moved : marked) << address
        end

        reply = "report_bind: version #{version_seq} bound — " \
                "citations=#{result[:citations].size} ordinals dense footnote block rendered standing=true" \
                " — sections=#{marked.size} bound of #{reader[:totals][:sections]} in the outline; " \
                "unplaced drafts not bound: #{reader[:totals][:unplaced]}"
        reply = "superseded version #{superseded_seq} — #{reply}" if superseded_seq
        unless moved.empty?
          named = moved.map do |address|
            row = draft_rows.fetch(address)
            rev = conn[:section_drafts].where(quest_id: quest_id, id: row[:id]).get(:revision)
            "#{address} (rev #{rev || row[:revision]})"
          end.join(", ")
          noun = moved.size == 1 ? "revision" : "revisions"
          pronoun = moved.size == 1 ? "it" : "them"
          reply += "; #{moved.size} newer #{noun} left unbound — #{named}: bind again to carry #{pronoun}"
        end
        reply
        rescue Sequel::UniqueConstraintViolation
          # THE RESIDUAL ARM (both racers past the re-check): the loser's mint
          # (uq_report_versions_quest_seq) or standing flip
          # (uq_report_versions_one_standing) lost the race — it maps ONLY to
          # the frozen VERSION-STANDING text, audited ok=false with the census
          # class; never a raw class in the reply or the audit. The mint's
          # violation rolls back inside with_minted_handle's savepoint, the
          # flip's inside its own — the read here names the winner's committed
          # version on a clean connection.
          seq = if (standing = conn[:report_versions].where(quest_id: quest_id, standing: true).first)
                  standing.fetch(:version_seq)
                else
                  conn[:report_versions].where(quest_id: quest_id).max(:version_seq) ||
                    version_seq || 1
                end
          refuse("report_bind", "version-standing", version: "version #{seq}")
        end
      end

      private

      # The unbound cells of a reader payload — the (2) selection, shared
      # with the in-lock re-check so both reads answer the SAME question.
      # I64 R10/D10: an ACCEPTED-unbound section STAYS in the bind's set
      # (acceptance is the loop's freeze for its version, never the
      # binder's — the landed `state == "drafted"` read would DROP an
      # accepted section out of the artifact; ENTRY 3 narrows the bind).
      def unbound_cells(payload)
        # I65 §S2.5 — the ACCEPTED set only (the landed `drafted` arm is
        # DELETED): a drafted section binds never (its loop is
        # synthesis(section) → verification(section)); the frontier is
        # labelled in the bound body instead.
        payload[:sections].select do |cell|
          cell[:state] == "accepted" && cell[:deliverable]
        end
      end

      # THE STALENESS MEASURE (R6) — DELEGATED (I65 R6b): ONE definition in
      # `Queries::StaleStanding` (the runner's `v_stale_standing` reads the
      # SAME answer through it); never a second copy that can drift.
      def stale_standing_version?(standing)
        Kquest::Queries::StaleStanding.new(conn: conn)
                                      .call(quest_id: quest_id, standing: standing)
      end

      # THE LABELLED OPEN FRONTIER (§S1): one line per promised section not
      # accepted, in outline order — state ∈ drafted · escalated · undrafted
      # · retired — then the unplaced drafts named by count and key. A
      # machine-written heading over the ONE payload's rows, never the
      # model's prose.
      def compose_frontier_block(coverage)
        lines = ["## Open frontier — not accepted"]
        rows = coverage[:chapters].flat_map { |ch| ch[:sections] }
        shown = rows.first(200)
        shown.each do |r|
          next if r[:state] == "accepted" || r[:state] == "bound"

          state = r[:state] == "retired" ? "retired" : (r[:escalated] ? "escalated" : r[:state] || "undrafted")
          lines << "- #{r[:address]} \"#{r[:title]}\" — #{state}"
        end
        if coverage[:unplaced].positive?
          keys = coverage[:unplaced_keys].map { |k| "\"#{k}\"" }.join(", ")
          more = coverage[:unplaced_more].positive? ? "; +#{coverage[:unplaced_more]} more" : ""
          lines << "- #{coverage[:unplaced]} unplaced draft(s) not bound (keys: #{keys}#{more})"
        end
        lines.join("\n")
      end

      # The draft ROWS of the unbound cells, by address — read THROUGH the
      # reader's `row_id` (the attached row's id: the survivor's OR any chain
      # member's resolves to that cell, D1/R2), never through the binder's
      # own identity match. A survivor-id lookup cannot see a row stored
      # under a chain member (the probe-A KeyError); the cell's row id is the
      # ONE fact that travels, and the ids drive the `bound_version_id`
      # UPDATE below (the table's only other reader-arm under lib/ beside
      # the writer's).
      def draft_rows_for(unbound)
        ids = unbound.filter_map { |cell| cell[:row_id] }
        rows = ids.empty? ? [] : conn[:section_drafts].where(id: ids).to_a
        by_id = rows.to_h { |row| [row[:id], row] }
        unbound.each_with_object({}) do |cell, h|
          row = by_id[cell[:row_id]]
          h[cell[:address]] = row if row
        end
      end

      # The composed section body (S2.3(4)): pre-order over the ONE reader's
      # sections. A chapter's heading renders iff the chapter section is in
      # the unbound set (heading + its own deliverable — D2: a chapter's
      # deliverable renders before its child sections') OR any descendant
      # section is (heading only — the chapter carries no deliverable of its
      # own then); each unbound section renders its heading + deliverable;
      # blocks join with a blank line; the body begins with one newline and
      # ends with one. Sections not in the unbound set are ABSENT.
      def compose_sections_body(reader, unbound, draft_rows)
        bound = unbound.map { |c| c[:address] }
        blocks = []
        reader[:sections].each do |cell|
          if cell[:kind] == "chapter"
            descendant_bound = reader[:sections].any? do |c|
              c[:kind] != "chapter" && bound.include?(c[:address]) &&
                c[:address].start_with?("#{cell[:address]}.")
            end
            if bound.include?(cell[:address])
              blocks << heading_line(cell, draft_rows)
            elsif descendant_bound
              blocks << chapter_heading_line(cell)
            end
          elsif bound.include?(cell[:address])
            blocks << heading_line(cell, draft_rows)
          end
        end
        "\n#{blocks.join("\n\n")}\n"
      end

      # ONE line (D15): the title's whitespace runs — newlines included —
      # collapse to single spaces before interpolation (the I55 hostile
      # fixture's forged heading is unrepresentable).
      def heading_line(cell, draft_rows)
        title = cell[:title].to_s.gsub(/\s+/, " ").strip
        deliverable = draft_rows.fetch(cell[:address])[:deliverable].to_s.strip
        "#{'#' * (cell[:level] + 1)} #{cell[:address]} #{title}\n#{deliverable}"
      end

      # A chapter heading rendered for its DESCENDANTS only: heading, no
      # deliverable (the chapter itself is not in the unbound set).
      def chapter_heading_line(cell)
        title = cell[:title].to_s.gsub(/\s+/, " ").strip
        "#{'#' * (cell[:level] + 1)} #{cell[:address]} #{title}"
      end

      # The %{section} slot's VALUE (R8): `in section <address> "<title>"` of
      # the FIRST unbound deliverable (outline order) that contains the
      # token — never a heading scan (SECTION_HEADING is gone). The title's
      # whitespace runs collapse (a refusal is ONE line, L13 — the same
      # collapse D15 gives composed headings).
      def locate_token(unbound, draft_rows, token)
        cell = unbound.find do |c|
          row = draft_rows[c[:address]]
          row && row[:deliverable].to_s.include?(token)
        end
        return "in this draft" unless cell

        "in section #{cell[:address]} \"#{cell[:title].to_s.gsub(/\s+/, ' ')}\""
      end

      # The parent's handle, read once per write (§G4 D7: a version row
      # carries only the quest's uuid, and the address needs the parent's
      # name).
      def quest_handle
        conn[:quests].where(id: quest_id).get(:handle)
      end
    end
  end
end

# frozen_string_literal: true

require "digest"

module Kquest
  module Queries
    # The citation-binding pass (I02 §9 / queries-i02.sql B1, transcribed —
    # R-026/R-027): the deterministic finalization algorithm.
    #   1. citation index  — the quest's staged corpus: EVERY quest_sources
    #                        row, every role (I02 DR-19: `role` is
    #                        provenance — how a document entered the corpus —
    #                        never a citation permission; the R-003 amendment)
    #                        ordered by (added_at, source_id); ordinals
    #                        1..N are RESERVED for this index (L10: stable,
    #                        cold-boot-recomputable, ranking-independent).
    #                        `[^n]` IS the staging ordinal `C<n>` source_list
    #                        renders (Kquest::Queries.source_index — one law).
    #   2. import manifest — sources cited OUTSIDE the corpus ride the
    #                        synthesis phase's result.imports (ordinal beyond
    #                        N, source urn, origin quest) — minted by
    #                        TOOLING, never by the model.
    #   3. extraction      — the inline ordinal tokens [^n] from the body.
    #   4. binding         — ordinal n → the n-th citation-index source if
    #                        n ≤ N; else the manifest entry; each binding
    #                        becomes ONE report_citations row (uq per
    #                        version — re-runs append nothing).
    #   5. footnote block  — rendered deterministically as
    #                        [^n]: <urn> — <title>, <canonical_url>, fetched
    #                        <YYYY-MM-DD> plus the import suffix.
    # Same body + corpus + manifest = same output, byte-for-byte.
    class ReportBinding
      ORDINAL_TOKEN = /\[\^([0-9]+)\]/.freeze
      HASH_TOKEN = /kb:[0-9A-Za-z]+/.freeze

      def initialize(conn:)
        @conn = conn
      end

      # The citation index (the staging ordinal space — the SAME index
      # source_list's C-ids resolve by, I14's Grounds ruling). Every staged
      # role, with NO role predicate at all — not a whitelist of today's two
      # roles: a new role must never be un-citable by omission again. The
      # pre-amendment `role = 'citable'` predicate emptied this index on
      # every fresh quest (a briefing stages `agenda`; I02 DR-19) while
      # source_list rendered C1..Cn — two "one law" indexes that disagreed,
      # and no `[^n]` resolved.
      def citation_index(user_id:, quest_id:)
        @conn[:quest_sources]
          .join(:sources,
                Sequel[:sources][:id] => Sequel[:quest_sources][:source_id],
                Sequel[:sources][:user_id] => Sequel[:quest_sources][:user_id])
          .where(Sequel[:quest_sources][:quest_id] => quest_id,
                 Sequel[:quest_sources][:user_id] => user_id)
          .order(Sequel[:quest_sources][:added_at], Sequel[:quest_sources][:source_id])
          .select(Sequel[:sources][:id], Sequel[:sources][:urn], Sequel[:sources][:title],
                  Sequel[:sources][:canonical_url], Sequel[:sources][:fetched_at])
          .to_a
      end

      # The import manifest (the synthesis phase's result.imports).
      def import_manifest(version_row)
        phase = @conn[:phases].where(id: version_row.fetch(:synthesis_phase_id)).first
        return [] unless phase && phase.fetch(:result)

        Array(phase.fetch(:result)).filter_map do |entry|
          next unless entry.is_a?(Hash)

          {ordinal: entry["ordinal"].to_i, source_urn: entry["source_urn"],
           from_quest: entry["from_quest"]}
        end
      end

      # The deterministic pass over one body. Returns {citations:,
      # footnote_block:, body_sha256:}; inserts nothing — the caller (the
      # tool) opens the ONE transaction.
      def bind(user_id:, quest_id:, version_row:, body:)
        index = citation_index(user_id: user_id, quest_id: quest_id)
        manifest = import_manifest(version_row)
        ordinals = body.scan(ORDINAL_TOKEN).map(&:first).map(&:to_i).sort.uniq

        citations = ordinals.map do |n|
          if n <= index.size
            src = index[n - 1]
            {ordinal: n, source_id: src[:id], imported: false, import_source_quest_id: nil,
             urn: src[:urn], title: src[:title], canonical_url: src[:canonical_url],
             fetched_at: src[:fetched_at]}
          elsif (entry = manifest.find { |m| m[:ordinal] == n })
            src = @conn[:sources].where(user_id: user_id, urn: entry[:source_urn]).first
            raise Kquest::Engine::Error, "import manifest ordinal #{n}: no source with urn " \
                                         "#{entry[:source_urn].inspect}" unless src

            {ordinal: n, source_id: nil, imported: true,
             import_source_quest_id: entry[:from_quest],
             urn: src[:urn], title: src[:title], canonical_url: src[:canonical_url],
             fetched_at: src[:fetched_at]}
          else
            raise Kquest::Engine::Error, "citation [^#{n}] does not resolve"
          end
        end

        {citations: citations, footnote_block: footnote_block(citations),
         body_sha256: Digest::SHA256.hexdigest(body)}
      end

      # ── the located values of the finisher's refusals (I02 DR-19) ────────
      # Pure functions of a draft body — no connection, no write.

      # A graph ALIAS in citation position ([^E37], [^K12], [^C3]): a marker
      # the pass cannot bind. ORDINAL_TOKEN extracts `[^n]` only, so the
      # numeric grammar SKIPS an alias marker and the numeric tokens would
      # bind standing beside it — never-silent (R-027) forbids that: the tool
      # refuses it before the pass. Returns the alias ("E37") of the FIRST
      # marker in the body, or nil.
      ALIAS_MARKER = /\[\^([EKC][0-9]+)\]/.freeze

      def self.alias_marker(body)
        body[ALIAS_MARKER, 1]
      end

      # The section heading report_draft writes for every section key
      # ("\n## <key>\n<body>", one per call).
      SECTION_HEADING = /^## (.+)$/.freeze

      # The %{section} slot's LOCATED value for a citation token in a draft
      # body — WHERE the token first appears (I02 DR-19; the slot is named
      # for what it accepts, ruling C): `in section "<key>"`, the nearest
      # `## ` heading at or before its first occurrence (report_draft's own
      # section key; a heading the model wrote inside a body reads the same
      # way — both name a place the writer can find). A key written more
      # than once says so: report_draft APPENDS a re-written key and never
      # replaces it — the crypto synthesis re-wrote six chapters twice
      # against that and could not see why the first copy still refused. A
      # body the store cannot attribute says so in one clause — never a
      # silent omission.
      def self.located(body, token)
        at = body.index(token)
        return "in this draft" unless at

        headings = []
        pos = 0
        while (m = SECTION_HEADING.match(body, pos))
          headings << m
          pos = m.end(0)
        end
        return "in a draft that carries no section headings — the place cannot be named" if headings.empty?

        before = headings.select { |m| m.begin(0) <= at }
        return "before the first section heading" if before.empty?

        key = before.last[1].strip
        writes = headings.count { |m| m[1].strip == key }
        repeat = if writes > 1
                   " (that key is written #{writes}× in this draft — " \
                     "report_draft appends a re-write, it never replaces)"
                 else
                   ""
                 end
        "in section \"#{key}\"#{repeat}"
      end

      # The footnote block (deterministic; fetched = date-granular, I02 §9).
      def footnote_block(citations)
        citations.map do |c|
          line = "[^#{c[:ordinal]}]: #{c[:urn]} — #{c[:title]}, #{c[:canonical_url]}, " \
                 "fetched #{c[:fetched_at].strftime('%Y-%m-%d')}"
          c[:imported] ? line + " [IMPORT from quest #{c[:import_source_quest_id]}]" : line
        end.join("\n")
      end
    end
  end
end

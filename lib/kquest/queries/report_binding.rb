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

      # The import manifest (the synthesis phase's result.imports). The phase
      # is the version row's own `synthesis_phase_id` — or, when called with
      # NO version row (the ONE section reader's `citations_resolve` pass),
      # the caller's `phase_id:` (the quest's newest synthesis phase, or nil:
      # the manifest is then empty). The landed call shape and output are
      # unchanged for version-row callers.
      def import_manifest(version_row, phase_id: nil)
        id = version_row ? version_row[:synthesis_phase_id] : phase_id
        phase = id && @conn[:phases].where(id: id).first
        return [] unless phase && phase.fetch(:result)

        Array(phase.fetch(:result)).filter_map do |entry|
          next unless entry.is_a?(Hash)

          {ordinal: entry["ordinal"].to_i, source_urn: entry["source_urn"],
           from_quest: entry["from_quest"]}
        end
      end

      # The deterministic pass over one body. Returns {citations:,
      # footnote_block:, body_sha256:}; inserts nothing — the caller (the
      # tool) opens the ONE transaction. `version_row` may be nil with the
      # manifest's phase passed as `phase_id:` (the reader's resolve pass).
      def bind(user_id:, quest_id:, version_row: nil, body:, phase_id: nil)
        index = citation_index(user_id: user_id, quest_id: quest_id)
        manifest = import_manifest(version_row, phase_id: phase_id)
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

      # The RESOLVE PASS (I70 `console-compose` D3): the reader's boolean —
      # TRUE iff every distinct inline ordinal `[^n]` of the body resolves
      # under `bind`'s law — answered WITHOUT fetching the index rows. The
      # operator refinement (Grounds §G1): the resolve consumes ONLY the
      # index's SIZE and the manifest's ordinals, so every row payload is
      # discarded and the pass is a COUNT, not an index fetch. The law is
      # bind's own arm, consumed at the boolean only:
      #   n <= count        — the staged corpus binds (the landed `[^0]`
      #                       arm rides the law exactly: `0 <= count` is
      #                       always true, never "fixed" here)
      #   else the manifest — an entry must carry the ordinal AND a source
      #                       with its urn must exist for the user (bind
      #                       raises `no source with urn` otherwise)
      # The count (COUNT(*) over the SAME quest_sources INNER JOIN sources
      # join — a count needs no order) and the manifest are computed ONCE
      # per instance (memoized): the reader builds ONE instance per
      # `SectionDrafts#call` and calls this per DISTINCT deliverable. The
      # equivalence with bind's success boolean is FROZEN as a shipped test
      # (test/queries/report_binding_resolve_test.rb — I64 R8b holds by
      # measurement, not prose). `bind` itself is UNCHANGED — the insert
      # path keeps fetching the rows and rendering the footnotes.
      def resolve?(user_id:, quest_id:, body:, phase_id: nil)
        count = index_count(user_id: user_id, quest_id: quest_id)
        manifest = manifest_for(phase_id: phase_id)
        body.scan(ORDINAL_TOKEN).map(&:first).map(&:to_i).sort.uniq.all? do |n|
          next true if n <= count

          entry = manifest.find { |m| m[:ordinal] == n }
          next false unless entry

          urn_staged?(user_id: user_id, urn: entry[:source_urn])
        end
      end

      # ── the located values of the finisher's refusals (I02 DR-19) ────────
      # Pure functions of a draft body — no connection, no write.

      # A graph ALIAS in citation position ([^E37], [^K12], [^C3]) or a
      # QUESTION HANDLE ([^kq:…], the ledger's grammar — D8's `kq:` arm): a
      # marker the pass cannot bind. ORDINAL_TOKEN extracts `[^n]` only, so
      # the numeric grammar SKIPS an alias marker and the numeric tokens
      # would bind standing beside it — never-silent (R-027; I02 DR-19)
      # forbids that: the tool refuses it before the pass. `[^n]` and
      # `[^note]` literals stay NON-markers (the landed law). Returns the
      # marker text ("E37", "kq:quest-AbCdEfGh12:claim-AbCdEfGh12") of the
      # FIRST marker in the body, or nil.
      ALIAS_MARKER = /\[\^((?:[EKC][0-9]+)|(?:kq:{1,2}[^\]\s]+))\]/.freeze

      def self.alias_marker(body)
        body[ALIAS_MARKER, 1]
      end

      # The footnote block (deterministic; fetched = date-granular, I02 §9).
      def footnote_block(citations)
        citations.map do |c|
          line = "[^#{c[:ordinal]}]: #{c[:urn]} — #{c[:title]}, #{c[:canonical_url]}, " \
                 "fetched #{c[:fetched_at].strftime('%Y-%m-%d')}"
          c[:imported] ? line + " [IMPORT from quest #{c[:import_source_quest_id]}]" : line
        end.join("\n")
      end

      private

      # The index's SIZE — COUNT(*) over the same join `citation_index` runs
      # (both user- and quest-scoped); a count needs no order and no rows.
      # Memoized per (user, quest): ONE query per instance, however many
      # deliverables resolve through it.
      def index_count(user_id:, quest_id:)
        @index_counts ||= {}
        @index_counts[[user_id, quest_id]] ||= @conn[:quest_sources]
                                               .join(:sources,
                                                     Sequel[:sources][:id] => Sequel[:quest_sources][:source_id],
                                                     Sequel[:sources][:user_id] => Sequel[:quest_sources][:user_id])
                                               .where(Sequel[:quest_sources][:quest_id] => quest_id,
                                                      Sequel[:quest_sources][:user_id] => user_id)
                                               .count
      end

      # The manifest, fetched ONCE per phase (memoized): the reader's own
      # `phase_id` read stays one per `SectionDrafts#call`, and the
      # manifest's phase-by-id read rides THIS memo — never per deliverable.
      def manifest_for(phase_id:)
        @manifests ||= {}
        @manifests[phase_id] ||= import_manifest(nil, phase_id: phase_id)
      end

      # The by-urn existence arm for imported ordinals beyond the count —
      # the same lookup `bind` runs, consumed as a boolean (memoized per
      # urn; the manifest's ordinals repeat across deliverables).
      def urn_staged?(user_id:, urn:)
        @urn_lookups ||= {}
        @urn_lookups[[user_id, urn]] ||=
          @conn[:sources].where(user_id: user_id, urn: urn).count.positive?
      end
    end
  end
end

# frozen_string_literal: true

module Kquest
  module Tools
    # The capped node listing (I05 §2 / L15): claims then evidence, id
    # ascending — principled order, never shuffled; the cold-boot overview;
    # cap continuation teaches, never silently truncates. The frozen answer
    # shape: `K<n> [urn] claim <text-snippet> …`.
    class List < Base
      tool_name "list"

      parameters do
        {"type" => "object",
         "properties" => {"label" => {"type" => "string"},
                          "after" => {"type" => "string"}}}
      end

      def execute(**args)
        label = args[:label] || "claim"
        refuse("list", "unknown-label", named: "UNKNOWN-LABEL: #{label}") unless %w[claim evidence].include?(label)

        cap = cfg("tools.cap_list_rows")
        snippet = 80
        rows = scope(label, args[:after]).limit(cap + 1).to_a

        # The 2026-11-28 teaching fix (the agent's "succeeded but returned
        # no output?" puzzle): an EMPTY listing says so, naming what's
        # empty and what builds it — never a silent "" that reads as a
        # broken tool.
        if rows.empty?
          return "no #{label} nodes yet — " +
                 (label == "claim" ?
                    "claims come from the decompose/frontier phases mining FETCHED citable " \
                    "sources — agenda documents count (web_search the primaries, then " \
                    "web_fetch or anchor the agenda docs directly)" :
                    "evidence nodes are created by citing byte ranges served from FETCHED " \
                    "citable sources")
        end

        lines = rows.first(cap).map do |row|
          if label == "claim"
            body = row.fetch(:text)
            "K#{row.fetch(:quest_seq)} [#{row.fetch(:urn)}] claim " \
              "#{body[0, snippet]}#{body.length > snippet ? '…' : ''}"
          else
            body = row.fetch(:reading)
            "E#{evidence_ordinal(row)} [bytes #{row.fetch(:byte_start)}–#{row.fetch(:byte_end)}] evidence " \
              "#{body[0, snippet]}#{body.length > snippet ? '…' : ''}"
          end
        end
        if rows.size > cap
          last = rows[cap - 1]
          lines << cap_note(n: cap, last_id: label == "claim" ? "K#{last.fetch(:quest_seq)}" : "E#{evidence_ordinal(last)}")
        end
        lines.join("\n")
      end

      private

      def scope(label, after)
        if label == "claim"
          ds = conn[:claims].where(quest_id: quest_id, user_id: user_id).order(:quest_seq)
          ds = ds.where(Sequel.lit("quest_seq > ?", issued_claim_ordinal(after))) if after
          ds
        else
          ds = conn[:evidence].where(quest_id: quest_id, user_id: user_id).order(:created_at, :id)
          ds = ds.where(Sequel.lit("(created_at, id) > (?, ?)", *after_cursor(after))) if after
          ds
        end
      end

      # The claim cursor's ISSUED-RANGE law (BACKLOG H3): the ordinal must
      # address a claim row this listing issued (an alias its lines or its
      # cap note rendered) — a well-formed K-cursor past the quest's last
      # quest_seq refuses with the SAME invalid-cursor line, never the
      # `no claim nodes yet` empty answer (a bad address is not an empty
      # listing).
      def issued_claim_ordinal(after)
        ordinal = cursor_ordinal(after, prefix: "K")
        max_seq = conn[:claims].where(quest_id: quest_id, user_id: user_id).max(:quest_seq) || 0
        refuse_cursor(after, prefix: "K") if ordinal > max_seq
        ordinal
      end

      # The evidence cursor resolves through the display ordinal; an
      # E-cursor that addresses no issued row is the SAME in-band refusal —
      # the terminal ArgumentError arm is gone (BACKLOG H3).
      def after_cursor(after)
        row = evidence_by_ordinal(cursor_ordinal(after, prefix: "E"))
        refuse_cursor(after, prefix: "E") unless row
        [row.fetch(:created_at), row.fetch(:id)]
      end
    end
  end
end

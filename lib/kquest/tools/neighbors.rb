# frozen_string_literal: true

module Kquest
  module Tools
    # Bounded-radius cycle-safe neighborhood of one node (I01 Q3's shape),
    # over derivation + evidence edges, capped at 50 aliases (T-CAP).
    class Neighbors < Base
      tool_name "neighbors"

      # The legal relation filter's vocabulary (BACKLOG H4 — the schema's
      # own enum).
      LEGAL_RELATION_TYPES = %w[derives_from supports contradicts].freeze

      parameters do
        {"type" => "object",
         "properties" => {"node" => {"type" => "string"},
                          "types" => {"type" => "array",
                                      "items" => {"type" => "string",
                                                  "enum" => %w[derives_from supports contradicts]}},
                          "direction" => {"type" => "string", "enum" => %w[both in out]}}}
      end

      def execute(**args)
        types = args[:types]
        # The relation filter is validated AT THE BOUNDARY (BACKLOG H4):
        # when present it must be an Array, NON-empty, and a subset of the
        # three edge relations — `[]` is a shape error, never "all" (the
        # live 2026-11-30 census: four raw PG::SyntaxError `IN ()` rows,
        # every one a legal `types: ["derives_from"]` filter the query
        # builder turned into an empty IN-list). `types: nil` keeps the
        # every-edge default.
        unless types.nil? || legal_relation_filter?(types)
          refuse("neighbors", "types-invalid", types: types.inspect)
        end
        node = find_node!(args[:node], tool: "neighbors", param: :node)

        cap = cfg("tools.cap_neighbors")
        rows = Kquest::Queries::Neighborhood.new(conn: conn)
                                            .hood(node.fetch(:id), user_id: user_id, quest_id: quest_id,
                                                  radius: 2, direction: args[:direction] || "both",
                                                  types: args[:types])
        aliases = rows.first(cap + 1).map do |r|
          preview =
            case r.fetch(:node_kind)
            when "claim"
              claim = conn[:claims].where(id: r.fetch(:node_id)).first
              "#{claim_alias(claim)} #{claim.fetch(:text)[0, 48]}"
            when "evidence"
              # the render-time slice (the record is the range + the
              # reading — the canonical snapshot bytes are pulled at render
              # time through the ONE canonical read)
              ev = conn[:evidence].where(id: r.fetch(:node_id)).first
              src = conn[:sources].where(id: ev.fetch(:source_id)).first
              cited = Kquest::Pipeline::ReadSnapshot.call(user_id: src.fetch(:user_id),
                                                          source_urn: src.fetch(:urn))
                                                  .byteslice(ev.fetch(:byte_start),
                                                             ev.fetch(:byte_end) - ev.fetch(:byte_start))
              "E#{evidence_ordinal(ev)} #{cited[0, 48]}"
            when "source" then "source #{r.fetch(:node_id)}"
            else "frontier #{r.fetch(:node_id)}"
            end
          "depth #{r.fetch(:depth)} #{r.fetch(:node_kind)}: #{preview}"
        end
        lines = aliases.first(cap)
        lines << cap_note(n: cap, last_id: node_id_last(rows[cap - 1])) if aliases.size > cap
        lines.empty? ? "#{claim_alias(node)} has no neighbors within radius 2" : lines.join("\n")
      end

      private

      # `types` is legal when it is an Array, NON-empty, and a subset of
      # the three edge relations (nil is absent — the every-edge default).
      def legal_relation_filter?(types)
        types.is_a?(Array) && !types.empty? && (types - LEGAL_RELATION_TYPES).empty?
      end

      def node_id_last(row) = row.fetch(:node_kind) + "/" + row.fetch(:node_id).to_s[0, 8]
    end
  end
end

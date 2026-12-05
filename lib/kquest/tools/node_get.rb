# frozen_string_literal: true

module Kquest
  module Tools
    # One CLAIM node by K-alias or urn (evidence E-ordinals are listed,
    # never resolved here), with its in/out edges and field values
    # (L15: the cold-boot reconstruction's store-backed read).
    class NodeGet < Base
      tool_name "node_get"

      parameters do
        {"type" => "object",
         "properties" => {"node" => {"type" => "string"}},
         "required" => ["node"]}
      end

      def execute(**args)
        # The E-id shape is LISTED, never resolved (BACKLOG H10): the live
        # audit rows passed evidence ordinals to node_get four times —
        # teach the listing route (with the resume cursor past the asked
        # ordinal) instead of refusing a truth-adjacent unknown-node.
        if (m = args[:node].to_s.match(/\AE\d+\z/))
          n = m[0].delete_prefix("E").to_i
          route = if n > 1
                    JSON.generate("label" => "evidence", "after" => "E#{n - 1}")
                  else
                    JSON.generate("label" => "evidence")
                  end
          refuse("node_get", "evidence-id", id: m[0], route: route)
        end
        node = find_node!(args[:node], tool: "node_get", param: :node)

        out_edges = conn[:claim_derivations].where(claim_id: node.fetch(:id)).order(:position).to_a
        in_edges = conn[:claim_derivations].where(parent_claim_id: node.fetch(:id)).order(:position).to_a
        evidence = conn[:evidence_edges].join(:evidence, Sequel[:evidence][:id] => Sequel[:evidence_edges][:evidence_id])
                                         .where(Sequel[:evidence_edges][:claim_id] => node.fetch(:id))
                                         .select(Sequel[:evidence_edges][:relation], Sequel[:evidence][:id]).to_a
        # β of ruling B′ (I01 DR-30): WHICH QUESTION the builder was answering
        # when it minted the claim — provenance, never the association. nil
        # when the claim was minted outside any question (the key is absent).
        built_for = node[:built_for_chapter_id] &&
                    conn[:chapters].where(id: node[:built_for_chapter_id]).first

        {
          alias: claim_alias(node), urn: node.fetch(:urn), label: "claim",
          text: node.fetch(:text),
          **(built_for ? {built_for: "built for ch.#{built_for[:position]} \"#{built_for[:title]}\""} : {}),
          terminal: node.fetch(:terminal_type) &&
                    {"type" => node.fetch(:terminal_type), "basis" => node.fetch(:terminal_basis)},
          derives_from: out_edges.map do |e|
            parent = conn[:claims].where(id: e.fetch(:parent_claim_id)).first
            {alias: claim_alias(parent), position: e.fetch(:position)}
          end,
          derived_from_by: in_edges.map do |e|
            child = conn[:claims].where(id: e.fetch(:claim_id)).first
            {alias: claim_alias(child), position: e.fetch(:position)}
          end,
          evidence: evidence.map { |e| "E#{evidence_ordinal(conn[:evidence].where(id: e.fetch(:id)).first)}" }
        }.to_json
      end
    end
  end
end

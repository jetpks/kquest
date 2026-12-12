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
         "properties" => {
           "node" => {"type" => "string",
                      "description" => "the node to read — a CLAIM by K-alias (K1) or kb:claim: urn, or ONE " \
                                       "evidence by its E-ordinal (\"E2\", as list label:\"evidence\" prints them)"}
         },
         "required" => ["node"]}
      end

      def execute(**args)
        # The E-id shape READS one evidence (I60 D13, amended 2026-12-08 —
        # a logged instrument change; the finding §8: five EVIDENCE-ID
        # refusals in one repair session — there was no evidence read; the
        # landed live audit passed evidence ordinals here four times). An
        # ordinal that matches no evidence of this quest refuses the
        # re-worded EVIDENCE-ID with the listing route.
        if (m = args[:node].to_s.match(/\AE\d+\z/))
          n = m[0].delete_prefix("E").to_i
          row = evidence_by_ordinal(n)
          unless row
            refuse("node_get", "evidence-id", id: m[0])
          end
          return evidence_render(n, row)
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

      private

      # The E-ordinal's reverse lookup (the dense rank's nth row in the
      # (created_at, id) order — evidence_ordinal's own ranking).
      def evidence_by_ordinal(n)
        return nil if n < 1

        conn[:evidence].where(user_id: user_id, quest_id: quest_id)
                       .order(:created_at, :id).offset(n - 1).first
      end

      # The evidence render (D13, §S1.7's key set): the source by C-id,
      # its urn/title, the byte range, the reading, the source's declared
      # independence, and the evidence's edges by position.
      def evidence_render(n, row)
        source = conn[:sources].where(id: row.fetch(:source_id)).first
        c_id = "C" + (Kquest::Queries.source_index(conn, user_id: user_id, quest_id: quest_id)
                       .index { |r| r[:id] == source[:id] }.to_i + 1).to_s
        edges = conn[:evidence_edges]
                .join(:claims, Sequel[:claims][:id] => Sequel[:evidence_edges][:claim_id])
                .where(Sequel[:evidence_edges][:evidence_id] => row.fetch(:id))
                .order(Sequel[:evidence_edges][:position])
                .select(Sequel[:evidence_edges][:position], Sequel[:evidence_edges][:relation],
                        Sequel[:claims][:quest_seq]).to_a
        independence = source[:independence_set_by] ? evidence_independence(source) : nil
        {
          alias: "E#{n}", label: "evidence", source: c_id,
          urn: source[:urn], title: source[:title],
          bytes: [row.fetch(:byte_start), row.fetch(:byte_end)],
          reading: row.fetch(:reading),
          independence: independence,
          edges: edges.map do |e|
            {alias: "K#{e.fetch(:quest_seq)}", relation: e.fetch(:relation),
             position: e.fetch(:position)}
          end
        }.to_json
      end

      # The source's declared independence cell: `kind→C<n>` when the
      # declaration references another staged source (the ONE C-id
      # derivation), else the bare kind.
      def evidence_independence(source)
        kind = source[:independence_kind]
        return kind.to_s if source[:independence_of].nil?

        of_id = source[:independence_of]
        c_id = Kquest::Queries.source_index(conn, user_id: user_id, quest_id: quest_id)
                              .each_with_index.find { |r, _| r[:id] == of_id }
        c_id ? "#{kind}→C#{c_id.last + 1}" : kind.to_s
      end
    end
  end
end

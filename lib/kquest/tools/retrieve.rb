# frozen_string_literal: true

module Kquest
  module Tools
    # Hybrid retrieval (I05 §7.3 / I03 families a–c): dense + FTS legs, RRF
    # fusion (K=60), per-user scoped, quest-scopable; NO model parameter
    # EVER — a call supplying a model field is refused (T-NOMODEL / I03
    # G-REG at the tool). The dense leg embeds the query text ONCE via
    # Queries::EmbedBridge; the FTS leg exists where the generated tsvector
    # exists (chunks — claims/needs ride the dense leg only).
    #
    # Each CHUNK hit writes ONE serve receipt through
    # Kquest::Tools::ServeReceipts covering the PREVIEW's byte range only —
    # [chunk.byte_start, chunk.byte_start + preview.bytesize) — the preview
    # is the served thing; citing deeper requires a read (supervisor ruling
    # 1). The chunk hit's rendered line carries the PREVIEW's absolute byte
    # coordinates — `bytes <byte_start>–<preview_end>` — the coordinates
    # the model may legally copy for evidence_add (the chunk id stays the
    # visible FETCH handle; the byte range is the cite handle). claim/
    # frontier_need hit lines are unchanged. The write rides the tool's own
    # conn (the harness savepoint): a refusal or failure writes nothing,
    # and `model-name-refused` precedes any insert.
    class Retrieve < Base
      tool_name "retrieve"

      parameters do
        {"type" => "object",
         "properties" => {"query" => {"type" => "string"},
                          "kinds" => {"type" => "array",
                                      "items" => {"type" => "string",
                                                  "enum" => %w[chunk claim frontier_need]}},
                          "limit" => {"type" => "integer"},
                          "quest" => {"type" => "string"},
                          "model" => {"type" => "string"}},
         "required" => ["query"]}
      end

      def execute(**args)
        # T-NOMODEL: retrieval takes no model — the registry is the only
        # model path and kquest resolves it; resubmit without the field.
        refuse("retrieve", "model-name-refused") if args.key?(:model)

        kinds = args[:kinds] || %w[chunk claim frontier_need]
        bridge = Kquest::Queries::EmbedBridge.new(conn: conn, config: config)
        hits = Kquest::Queries::RetrieveHybrid.new(conn: conn, bridge: bridge)
                                              .search(user_id: user_id,
                                                      quest_id: args[:quest],
                                                      query: args[:query], kinds: kinds,
                                                      limit: args[:limit] || 10)
        record_receipts!(hits)
        hits.map do |h|
          scope = h.urn ? " [#{h.urn}]" : ""
          coords = h.kind == "chunk" && h.byte_start ?
                     " bytes #{h.byte_start}–#{h.byte_start + h.preview.bytesize}" : ""
          "[#{h.kind}] #{h.id}#{scope}#{coords} rrf=#{h.rrf.round(4)} — #{h.preview}"
        end.join("\n")
      end

      private

      # The chunk-hit receipts: ONE per hit, covering the preview's byte
      # range only, grouped per source. Quest-scoped to the SESSION's quest
      # (never the optional `quest` search parameter) and session-stamped.
      def record_receipts!(hits)
        hits.select { |h| h.kind == "chunk" && h.source_id && h.byte_start }
            .group_by(&:source_id)
            .each do |source_id, chunk_hits|
          Kquest::Tools::ServeReceipts.record(
            conn,
            user_id: session.fetch(:user_id),
            quest_id: session.fetch(:quest_id),
            session_id: session.fetch(:id),
            source_id: source_id,
            ranges: chunk_hits.map { |h| [h.byte_start, h.byte_start + h.preview.bytesize] }
          )
        end
        nil
      end
    end
  end
end

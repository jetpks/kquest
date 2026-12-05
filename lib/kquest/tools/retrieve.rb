# frozen_string_literal: true

module Kquest
  module Tools
    # Hybrid retrieval (I05 §7.3 / I03 families a–c): dense + FTS legs, RRF
    # fusion (K=60), user- AND quest-scoped by default — the SESSION's quest
    # on every leg; cross_quest: true is the explicit opt-in whose foreign
    # hits name their quest of origin (the uuid-shaped `quest` parameter is
    # refused — H8); NO model parameter EVER — a call supplying a model
    # field is refused (T-NOMODEL / I03 G-REG at the tool). Neither retired
    # field is ADVERTISED in the schema (I05 DR-14, the stage-2 live
    # observation on quest 58020251): both are refused for ANY value, and
    # advertising them invited the synthesis model to pass model:"local"
    # and be refused — a trap parameter. The refusals stay as the catch for
    # a hallucinated field; `fields.rb` RESERVED still lists both so the
    # keys reach `execute` to be refused. The dense leg embeds the query text ONCE via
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
                          "cross_quest" => {"type" => "boolean"}},
         "required" => ["query"]}
      end

      def execute(**args)
        # T-NOMODEL: retrieval takes no model — the registry is the only
        # model path and kquest resolves it; resubmit without the field.
        refuse("retrieve", "model-name-refused") if args.key?(:model)

        # H8 (the operator's 2026-11-30 ruling): retrieve is scoped to the
        # SESSION's quest on every leg — per-quest K/C/E ordinals and
        # session-quest read receipts make a foreign hit uncitable here.
        # The uuid-shaped `quest` parameter is RETIRED (it scoped the
        # search across quests while receipts stayed session-quest-local —
        # a silent wrong-scope); cross-quest is the explicit boolean
        # opt-in, and a foreign hit on that path names its quest of origin.
        # A cross_quest that is not a JSON boolean — the string "true", a
        # number, nil — is refused; `false` is the schema-legal explicit
        # default (the rig's cross_quest: false case), `true` the sweep.
        if args.key?(:quest)
          refuse("retrieve", "quest-param-refused",
                 got: "quest:#{args[:quest].inspect}")
        end
        if args.key?(:cross_quest) && ![true, false].include?(args[:cross_quest])
          refuse("retrieve", "quest-param-refused",
                 got: "cross_quest:#{args[:cross_quest].inspect}")
        end

        kinds = args[:kinds] || %w[chunk claim frontier_need]
        cross = args[:cross_quest] == true
        bridge = Kquest::Queries::EmbedBridge.new(conn: conn, config: config)
        hits = Kquest::Queries::RetrieveHybrid.new(conn: conn, bridge: bridge)
                                              .search(user_id: user_id,
                                                      quest_id: quest_id,
                                                      cross_quest: cross,
                                                      query: args[:query], kinds: kinds,
                                                      limit: args[:limit] || 10)
        # The zero-match answer (I05 DR-16): an empty result rendered as ""
        # read as a broken tool — two fresh quests' sessions were shown the
        # empty string for `kinds: ["frontier_need"]` (needs ride the dense
        # leg only and were never embedded). The frozen `### answer:`
        # segment (the source_grep zero-matches precedent, I15), the call's
        # own kinds located — never the silent "".
        return Texts.answer("retrieve", "no-matches", kinds: kinds.join(", ")) if hits.empty?

        record_receipts!(hits)
        hits.map do |h|
          scope = h.urn ? " [#{h.urn}]" : ""
          coords = h.kind == "chunk" && h.byte_start ?
                     " bytes #{h.byte_start}–#{h.byte_start + h.preview.bytesize}" : ""
          # The foreign-quest token (H8): between the scope urn and the
          # byte coordinates, ONLY on the opt-in path, ONLY for hits not
          # staged/owned by the session quest — the default path renders
          # exactly as before.
          foreign = (h.quests.map(&:to_s) - [quest_id.to_s]).sort
          token = cross && foreign.any? ? " quest=#{foreign.join(",")}" : ""
          "[#{h.kind}] #{h.id}#{scope}#{token}#{coords} rrf=#{h.rrf.round(4)} — #{h.preview}"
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

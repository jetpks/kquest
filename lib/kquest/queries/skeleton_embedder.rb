# frozen_string_literal: true

module Kquest
  module Queries
    # EMBED THE SKELETON (stage 1 step (5); operator 2026-12-02: "embed
    # everything we can"). The I03 substrate embedded 43,936 chunks — the
    # retrieval floor — and stopped there: 2 claims, 0 needs, no chapters.
    # This embeds the three things above the floor so cosine can rank
    # "closest related" before any model is asked to confirm:
    #
    #   claim         — claims.text (the graph's nodes)
    #   frontier_need — frontier_entries.need, OPEN only (the map)
    #   chapter       — chapters.intent || title (the skeleton's questions)
    #
    # Idempotent on TEXT: a target whose stored `embedded_text` equals its
    # current text is skipped; changed text is re-embedded (latest wins, the
    # I03 replace_vector! shape). One embed_jobs row per (model, kind, quest)
    # carries the run's provenance (idem_key, counts, state); the embedding
    # calls go through EmbedBridge like every other embed.
    #
    # Driven by script/embed_skeleton.rb. The bridge is injected.
    class SkeletonEmbedder
      KINDS = {claim: :claim_id, frontier_need: :need_id, chapter: :chapter_id}.freeze
      BATCH = 64

      def initialize(conn:, bridge:)
        @conn = conn
        @bridge = bridge
      end

      def model_id = @bridge.model_id

      # {kind => [{id:, text:}]} — only the targets that need (re)embedding.
      def plan(quest_id:)
        KINDS.to_h { |kind, id_col| [kind, pending(kind, id_col, quest_id)] }
      end

      def embedded?(kind, id_col, id, text)
        row = table.where(model_id: model_id, id_col => id).first
        row && row[:embedded_text] == text
      end

      # Embeds every pending target; returns {kind => embedded_count}.
      # `session` is {id:, phase_id:} — the operator session the run rides
      # (usage_events.phase_id/session_id are NOT NULL; the pipeline grounds
      # them on the triggering phase, this has none). One usage_event per job
      # carries the accumulated bridge usage — the D10 law: a complete job
      # must show its spend (ck_embed_jobs_complete_spend).
      def embed!(quest_id:, user_id:, session:, on_batch: nil)
        KINDS.to_h do |kind, id_col|
          targets = pending(kind, id_col, quest_id)
          n = 0
          unless targets.empty?
            job = job_row(kind, quest_id, user_id, targets.size)
            prompt_tokens = 0
            total_tokens = 0
            targets.each_slice(BATCH).with_index do |batch, i|
              result = @bridge.embed(batch.map { |t| t[:text] })
              raise "embeddings reply is not batch-aligned" unless result[:vectors].size == batch.size
              prompt_tokens += result[:usage][:prompt_tokens]
              total_tokens += result[:usage][:total_tokens]
              @conn.transaction do
                batch.zip(result[:vectors]).each { |t, vec| replace_vector!(kind, id_col, user_id, job, t, vec) }
                @conn[:embed_jobs].where(id: job[:id]).update(done_items: Sequel[:done_items] + batch.size)
              end
              n += batch.size
              on_batch&.call(kind, i + 1, (targets.size.to_f / BATCH).ceil, batch.size)
            end
            complete_with_spend!(job, quest_id, user_id, session, targets.size, prompt_tokens, total_tokens)
          end
          [kind, n]
        end
      end

      def complete_with_spend!(job, quest_id, user_id, session, total_items, prompt_tokens, total_tokens)
        @conn.transaction do
          usage_event_id = @conn[:usage_events].insert(
            user_id: user_id, quest_id: quest_id, phase_id: session[:phase_id], session_id: session[:id],
            kind: "embedding", model: @bridge.model_row[:wire_name],
            input_tokens: prompt_tokens, output_tokens: 0, cache_read_tokens: 0, cache_write_tokens: 0,
            reasoning_tokens: 0
          )
          @conn[:embed_jobs].where(id: job[:id]).update(
            state: "complete", total_items: total_items, done_items: total_items,
            usage_event_id: usage_event_id, ended_at: Time.now
          )
        end
      end

      private

      def table = @conn[@bridge.table.to_sym]

      def texts(kind, quest_id)
        case kind
        when :claim
          @conn[:claims].where(quest_id: quest_id).select(:id, :text).to_a.map { |r| {id: r[:id], text: clip(r[:text])} }
        when :frontier_need
          # I65-R13's sibling (the chapter leg's own precedent below): this
          # leg's payload is compared WHOLE by AC2's identity, so the read's
          # order must be the outline's own rank law (opened_at, id —
          # ContractedOutline's question_seq rank), never the planner's
          # (the serial's first exercise served [descent, root] once).
          @conn[:frontier_entries].where(quest_id: quest_id, state: "open")
              .order(Sequel[:opened_at], :id).select(:id, :need).to_a
              .map { |r| {id: r[:id], text: clip(r[:need])} }
        when :chapter
          # EXCL (§S2 row 15): no vector for a row no reader can consume —
          # both consumers of chapter vectors filter `state: "active"` at read
          # time, so a staged vector would be dead weight. The need leg above
          # already reads `state='open'`, so a staged question is out by
          # construction.
          #
          # POSITION ORDER (the 2026-12-07 re-entry): the base carried no
          # ORDER BY here and this leg's payload is compared whole by AC2's
          # identity, so the read's order was the planner's — a staged row (or
          # a plan change) could hand back [U7, U2] where the clean build read
          # [U2, U7] and the equality failed on nothing but row order. A
          # chapter's position IS its order (uq_chapters_quest_position), so
          # the stable read is the property, not a fixture sort.
          @conn[:chapters].where(quest_id: quest_id).exclude(state: "proposed")
              .order(:position).select(:id, :title, :intent).to_a
              .map { |r| {id: r[:id], text: clip(r[:intent] || r[:title])} }
        end
      end

      def pending(kind, id_col, quest_id)
        texts(kind, quest_id).reject { |t| embedded?(kind, id_col, t[:id], t[:text]) }
      end

      def clip(text)
        s = text.to_s.strip
        max = @bridge.model_row[:input_max_chars]
        s.length > max ? s[0, max] : s
      end

      # One job row per (model, kind, quest): reused across runs so the
      # idem_key is the provenance; counts reset per run.
      def job_row(kind, quest_id, user_id, total)
        idem = "embed:#{model_id}:#{kind}:skeleton:quest:#{quest_id}"
        row = @conn[:embed_jobs].where(idem_key: idem).first
        if row
          @conn[:embed_jobs].where(id: row[:id]).update(
            state: "running", total_items: total, done_items: 0, started_at: Time.now, ended_at: nil
          )
          @conn[:embed_jobs].where(id: row[:id]).first
        else
          id = @conn[:embed_jobs].insert(
            user_id: user_id, quest_id: quest_id, kind: "embed", model_id: model_id, target_kind: kind.to_s,
            state: "running", idem_key: idem, total_items: total, done_items: 0, started_at: Time.now
          )
          @conn[:embed_jobs].where(id: id).first
        end
      end

      def replace_vector!(kind, id_col, user_id, job, target, floats)
        table.where(model_id: model_id, id_col => target[:id]).delete
        table.insert(
          model_id: model_id, model_status: "active", user_id: user_id, target_kind: kind.to_s,
          id_col => target[:id], embedding: "[" + floats.join(",") + "]",
          embedded_text: target[:text], job_id: job[:id], embedded_at: Time.now
        )
      end
    end
  end
end

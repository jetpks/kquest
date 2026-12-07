# frozen_string_literal: true

require "json"
require_relative "json_array"

module Kquest
  module Queries
    # Link claims to chapters as a PROPOSAL (stage 1 step (5); operator
    # 2026-12-02: "embed everything we can"). Cosine RANKS — each claim's top-3
    # chapters by embedding distance ride into the prompt as a hint — and the
    # model JUDGES which chapter(s) the claim serves as evidence under (its
    # role is question-relative; a claim may serve two). Against the truth
    # quest's report (its own chapter→K footnotes), pure cosine put the
    # report's chapter in the top-3 only 63% of the time — the chapter INTENT
    # is an abstract question, the claims are dense theses — so cosine is a
    # featured input, never the gate.
    #
    # Chunked (CHUNK claims per completion), injected completion, halving
    # fallback on an unparseable chunk, rejections recorded, operator links
    # untouched unless overwrite. Provenance: set_by 'model', the reason,
    # and the cosine to each chosen chapter.
    class ChapterClaimLinker
      CHUNK = Integer(ENV.fetch("KQUEST_LINKER_CHUNK", "5"), 10)
      TOP_K = 3

      INSTRUCTIONS = <<~TXT.freeze
        You are linking research claims to the chapters of a research skeleton.
        Each chapter is a question the quest is asking. A claim SERVES a chapter
        when the chapter's answer would cite it as evidence. A claim's role is
        question-relative: it may serve more than one chapter, or none (a claim
        nothing cites stays unlinked — that is honest, not a failure).

        For each claim, read the chapter questions and the claim, and name the
        ONE chapter it most directly serves — the one whose answer would quote
        or rely on it — or none. An embedding hint names the three nearest
        chapters by cosine: use it as a lead, not a verdict (the nearest by
        wording is often not the chapter that cites it), but the answer is
        almost always one of the three.

        Rules:
        - "Serves" means the chapter's answer would quote or rely on this claim.
          Shared vocabulary alone is not serving — but a claim that bears on the
          chapter's question DOES serve it even if the wording differs.
        - Link generously: a wrong link is one click to undo; a missing link is
          never found. Name none only when the claim truly bears on no chapter.
        - The reason is one short clause naming what the claim gives the chapter.
        - Decide each claim in one line of thought; do not deliberate at length.
        - Output STRICT JSON only: an array, one object per claim, in order:
          {"claim_seq": <n>, "chapter": <position or null>, "reason": "..."}
      TXT

      def initialize(conn:, complete:, table: :emb_bge_m3_1024)
        @conn = conn
        @complete = complete
        @table = table
      end

      def chapters(quest_id:)
        @conn[:chapters].where(quest_id: quest_id, state: "active").order(:position)
                        .select(:id, :position, :title, :intent).to_a
      end

      # Claims with an embedding and (unless overwrite) no link yet, with their top-K chapters.
      def claims(quest_id:, overwrite: false, only_seqs: nil)
        c = Sequel[:claims]
        ds = @conn[:claims].where(c[:quest_id] => quest_id)
                           .join(@table, claim_id: :id)
                           .select(c[:id], c[:quest_seq], c[:text])
        unless overwrite
          linked = @conn[:chapter_claims].where(quest_id: quest_id).where { chapter_claims[:claim_id] =~ c[:id] }
          ds = ds.where(~Sequel.exists(linked))
        end
        ds = ds.where(c[:quest_seq] => only_seqs) if only_seqs
        ds.order(c[:quest_seq]).to_a.map { |r| r.merge(text: r[:text].to_s.strip[0, 500], hint: topk(r[:id], quest_id)) }
      end

      def proposals(quest_id:, overwrite: false, only_seqs: nil)
        chapters = chapters(quest_id: quest_id)
        rows = claims(quest_id: quest_id, overwrite: overwrite, only_seqs: only_seqs)
        return {links: [], rejected: [], considered: 0} if rows.empty?

        by_position = chapters.to_h { |c| [c[:position], c[:id]] }
        seen = {}
        rejected = []
        rows.each_slice(CHUNK).each_with_index do |slice, idx|
          @on_chunk&.call(idx + 1, (rows.size.to_f / CHUNK).ceil, slice.size)
          ask(slice, chapters, by_position, seen, rejected)
        end
        {links: seen.values, rejected: rejected, considered: rows.size}
      end

      attr_writer :on_chunk, :on_split

      # Writes proposals as model links. Returns the number written.
      def apply!(quest_id:, user_id:, links:, overwrite: false)
        n = 0
        links.each do |l|
          @conn[:chapter_claims].where(quest_id: quest_id, chapter_id: l[:chapter_id], claim_id: l[:claim_id]).delete if overwrite
          next if @conn[:chapter_claims].where(quest_id: quest_id, chapter_id: l[:chapter_id], claim_id: l[:claim_id]).first

          @conn[:chapter_claims].insert(user_id: user_id, quest_id: quest_id, chapter_id: l[:chapter_id],
                                        claim_id: l[:claim_id], role: "supporting", set_by: "model",
                                        reason: l[:reason], cosine: l[:cosine])
          n += 1
        end
        n
      end

      private

      # [{position:, cosine:}] nearest TOP_K chapters for a claim, by embedding.
      def topk(claim_id, quest_id)
        rows = @conn.fetch(<<~SQL, quest_id, claim_id).to_a
          SELECT c.position, (a.embedding <=> e.embedding) AS d
          FROM #{@table} a
          JOIN chapters c ON c.quest_id = ?
          JOIN #{@table} e ON e.chapter_id = c.id AND e.target_kind = 'chapter'
          WHERE a.claim_id = ? AND a.target_kind = 'claim'
          ORDER BY d LIMIT #{TOP_K}
        SQL
        rows.map { |r| {position: r[:position], cosine: r[:d].to_f.round(4)} }
      end

      def ask(slice, chapters, by_position, seen, rejected)
        raw = JsonArray.parse(@complete.call(instructions: INSTRUCTIONS, prompt: prompt(chapters, slice)))
        ingest(raw, slice, chapters, by_position, seen, rejected)
      rescue JsonArray::NoArray
        # The model named none and answered in prose: a valid verdict for the
        # whole slice, not a failure to halve on.
        slice.each { |c| rejected << [c[:quest_seq], :none_named] }
      rescue ArgumentError
        raise if ENV["KQUEST_LINKER_STRICT"]

        if slice.size > 1
          @on_split&.call(slice.size)
          mid = slice.size / 2
          ask(slice[0, mid], chapters, by_position, seen, rejected)
          ask(slice[mid..], chapters, by_position, seen, rejected)
        end
      end

      def ingest(raw, slice, chapters, by_position, seen, rejected)
        by_seq = slice.to_h { |c| [c[:quest_seq], c] }
        Array(raw).each do |row|
          next unless row.is_a?(Hash)

          seq = row["claim_seq"].to_i
          claim = by_seq[seq]
          unless claim
            rejected << [seq, :unknown_claim]
            next
          end
          reason = row["reason"].to_s.strip
          chosen = row.key?("chapter") ? [row["chapter"]] : Array(row["chapters"])
          chosen.map { |p| by_position[p.to_i] }.compact.each do |chapter_id|
            pos = chapters.find { |c| c[:id] == chapter_id }[:position]
            next if seen.key?([chapter_id, claim[:id]])

            seen[[chapter_id, claim[:id]]] = {claim_id: claim[:id], chapter_id: chapter_id, user_id: nil,
                                              claim_seq: seq, position: pos, reason: reason,
                                              cosine: claim[:hint].find { |h| h[:position] == pos }&.fetch(:cosine, nil)}
          end
          rejected << [seq, :no_chapter] if chosen.compact.empty?
        end
      end

      def prompt(chapters, slice)
        <<~TXT
          THE SKELETON (the questions this quest is asking):
          #{chapters.map { |c| "#{c[:position]}. #{c[:title]}\n   intent: #{c[:intent]}" }.join("\n\n")}

          THE CLAIMS (#{slice.size}):
          #{slice.each_with_index.map { |c, i|
               "[#{i + 1}] K#{c[:quest_seq]}  (embedding hint: #{c[:hint].map { |h| "ch.#{h[:position]} #{h[:cosine]}" }.join(', ')})\n" \
               "    #{c[:text]}"
             }.join("\n\n")}

          For each claim name the one chapter it serves (or null). Strict JSON array, in order.
        TXT
      end

    end
  end
end

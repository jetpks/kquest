# frozen_string_literal: true

require "json"
require_relative "json_array"

module Kquest
  module Queries
    # Triage as a PROPOSAL (stage 1 step (4), re-shaped by the operator's
    # ruling of 2026-12-02: *"this is exactly the kind of work i would expect
    # an llm to be good at and delegate to it"*). For every open question on
    # the map, the model reads the skeleton and the question and proposes:
    #   beside chapter N — because the chapter's answer hinges on this gap; or
    #   filed (null)   — a real gap, but not one the quest is asking.
    # The operator REVIEWS (the page shows each filing with its reason) and
    # overrides through the file-beside door; nobody performs the clicks.
    #
    # The completion is injected (`complete:`), so the parsing and the apply
    # are testable without a model. `script/propose_chapter_adjacency.rb`
    # wires the real desk (operator session, spend recorded).
    #
    # Chunked calls: the model sees the WHOLE skeleton and a slice of the
    # open set (CHUNK needs) per call, so "which chapter, if any" is answered
    # against every chapter without the reasoning running unbounded — the
    # first attempt asked for all 56 at once and the model spent its whole
    # output budget thinking (37k chars, zero text). Consistency across
    # chunks comes from the same skeleton and the same instructions.
    class ChapterAdjacencyProposer
      CHUNK = Integer(ENV.fetch("KQUEST_PROPOSER_CHUNK", "10"), 10)
      INSTRUCTIONS = <<~TXT.freeze
        You are filing open research questions beside the chapters of a research skeleton.
        Each question was posed during research as a gap the model could not close while
        anchoring a claim. For each one, decide ONE thing: does the chapter's ANSWER hinge on
        this gap staying open? If a chapter's answer would change without it, file the question
        beside that chapter. If no chapter's answer hinges on it, leave it filed (null) — it is
        a real gap, just not one this quest is asking.

        Rules:
        - File beside at most ONE chapter per question: the one whose question it most directly
          serves. Ties go to filed.
        - "Interesting", "would strengthen", or "is adjacent to" are NOT filing reasons. Only
          "the answer hinges on it" files.
        - The reason is one sentence in the operator's voice naming the rule you applied —
          e.g. "ch. 7's verdict on judge validity depends on whether scores predict outcomes",
          or "strengthens one ch. 4 claim; the chapter's answer stands without it".
        - Output STRICT JSON only: an array of objects, one per question, in the order given:
          {"entry_id": "...", "chapter": <position number or null>, "reason": "..."}
      TXT

      def initialize(conn:, complete:)
        @conn = conn
        @complete = complete
      end

      # The open questions with their subject claim for context, in mass order,
      # ROOT-LEVEL only (I48 `question-tree`): a DESCENT is filed by its branch
      # ROOT, so proposing a chapter for it would be the second parent the DDL
      # makes unrepresentable — it is not a candidate here. The claims join is
      # LEFT because a question may have no claim; the need is its own text.
      def open_needs(quest_id:)
        vq = Sequel[:v_question]
        @conn[:v_question]
          .where(vq[:quest_id] => quest_id, vq[:state] => "open")
          .where(vq[:parent_id] => nil)
          .left_join(:claims, id: vq[:claim_id], quest_id: vq[:quest_id])
          .select(vq[:id].as(:entry_id), vq[:question_seq], vq[:claim_seq],
                  vq[:need], Sequel[:claims][:text])
          .order(Sequel.desc(vq[:mass]), vq[:question_seq])
          .to_a
      end

      def chapters(quest_id:)
        @conn[:chapters].where(quest_id: quest_id, state: "active").order(:position)
                        .select(:id, :position, :title, :intent).to_a
      end

      # → [{entry_id:, chapter_position:, chapter_id:, reason:}] — chapter_id nil when filed.
      # Unknown entry_ids and positions in the model's output are dropped
      # (recorded in `rejected`); a missing entry is a proposal of "filed"
      # with reason "no proposal".
      def proposals(quest_id:)
        chapters = chapters(quest_id: quest_id)
        needs = open_needs(quest_id: quest_id)
        return [] if needs.empty?

        by_position = chapters.to_h { |c| [c[:position], c[:id]] }
        seen = {}
        rejected = []
        chunks = needs.each_slice(CHUNK).to_a
        chunks.each_with_index do |slice, idx|
          @on_chunk&.call(idx + 1, chunks.size, slice.size)
          ask(slice, chapters, by_position, seen, rejected)
        end
        needs.each do |n|
          next if seen.key?(n[:entry_id].to_s)

          seen[n[:entry_id].to_s] = {entry_id: n[:entry_id].to_s, chapter_position: nil,
                                     chapter_id: nil, reason: "no proposal"}
        end
        @last_rejected = rejected
        seen.values
      end

      # Progress hooks: on_chunk.(index, total, size); on_split.(size) when a
      # chunk came back unparseable and is being halved.
      attr_writer :on_chunk, :on_split

      attr_reader :last_rejected

      private

      # One chunk, with a fallback: a reasoning model can spend its whole
      # output budget thinking and return no text (observed: 72k chars of
      # thinking, zero text). When a chunk comes back unparseable, HALVE it
      # and ask again; a single need that still fails is recorded as "no
      # parseable output" rather than aborting the run.
      def ask(slice, chapters, by_position, seen, rejected)
        raw = JsonArray.parse(@complete.call(instructions: INSTRUCTIONS, prompt: prompt(chapters, slice)))
        ingest(raw, slice, by_position, seen, rejected)
      rescue JsonArray::NoArray
        # The model named none and answered in prose: a valid verdict for the
        # whole slice. The missing-entry pass records each as "no proposal".
        slice.each { |n| rejected << [n[:entry_id].to_s, :none_named] }
      rescue ArgumentError
        raise if ENV["KQUEST_PROPOSER_STRICT"]

        if slice.size > 1
          @on_split&.call(slice.size)
          mid = slice.size / 2
          ask(slice[0, mid], chapters, by_position, seen, rejected)
          ask(slice[mid..], chapters, by_position, seen, rejected)
        else
          entry_id = slice.first[:entry_id].to_s
          seen[entry_id] = {entry_id: entry_id, chapter_position: nil, chapter_id: nil,
                            reason: "no parseable output from the model"}
          rejected << [entry_id, :unparseable]
        end
      end

      def ingest(raw, slice, by_position, seen, rejected)
        Array(raw).each do |row|
          next unless row.is_a?(Hash)

          entry_id = row["entry_id"].to_s
          position = row["chapter"]
          reason = row["reason"].to_s.strip
          unless slice.any? { |n| n[:entry_id].to_s == entry_id }
            rejected << [entry_id, :unknown_entry]
            next
          end
          chapter_id = position.nil? ? nil : by_position[position.to_i]
          if !position.nil? && chapter_id.nil?
            rejected << [entry_id, :unknown_chapter]
            next
          end
          seen[entry_id] = {entry_id: entry_id, chapter_position: position&.to_i,
                            chapter_id: chapter_id, reason: reason}
        end
      end

      public

      # Writes the proposals as MODEL filings: chapter_id + reason + set_by.
      # Operator-set filings are left alone unless `overwrite: true`.
      def apply!(quest_id:, proposals:, overwrite: false)
        written = 0
        proposals.each do |p|
          entry = @conn[:frontier_entries].where(id: p[:entry_id], quest_id: quest_id).first
          next unless entry
          # A DESCENT is filed by its branch ROOT (I48 `question-tree`): the
          # filing door's own refusal, enforced here before the write so a bulk
          # apply can never reach `ck_frontier_parent_exclusive` as a raw error.
          next if entry[:parent_id]
          next if !overwrite && entry[:chapter_set_by] == "operator"

          @conn[:frontier_entries].where(id: p[:entry_id]).update(
            chapter_id: p[:chapter_id], chapter_set_by: p[:chapter_id] ? "model" : nil,
            chapter_reason: p[:chapter_id] ? p[:reason] : nil
          )
          written += 1
        end
        written
      end

      private

      def prompt(chapters, needs)
        <<~TXT
          THE SKELETON (the questions this quest is asking):
          #{chapters.map { |c| "#{c[:position]}. #{c[:title]}\n   intent: #{c[:intent]}" }.join("\n\n")}

          THE OPEN QUESTIONS (#{needs.size}), each with the claim it was posed on:
          #{needs.each_with_index.map { |n, i|
               "[#{i + 1}] entry_id=#{n[:entry_id]} (K#{n[:claim_seq]})\n    question: #{n[:need].to_s.strip}\n    claim: #{n[:text].to_s.strip[0, 400]}"
             }.join("\n\n")}

          File each beside at most one chapter, or leave it filed. Strict JSON array, in order.
        TXT
      end

    end
  end
end

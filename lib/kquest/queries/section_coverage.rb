# frozen_string_literal: true

require_relative "contracted_outline"
require_relative "report_baseline"
require_relative "theta"

module Kquest
  module Queries
    # THE ONE COVERAGE READER (I65 `ladder-assembly` §S2.1; supervisor
    # rulings R3/R4). Accepted coverage is ONE number — accepted ÷ promised —
    # read by the console, the Frontier panel, the report's honesty frame and
    # the thin-set signal; nothing recomputes it (I49's rule: one reader,
    # many presentations).
    #
    # THE DENOMINATOR (R3) is the baseline v000's QUESTION-kind rows — "a
    # section is a surviving question of the contracted outline" (the naming
    # law, BRIEF §6 L22); chapter rows are the GROUPING, never counted
    # (`promised_chapters` is stated beside). A quest with no baseline yet is
    # read against the LIVE outline and says so (`denominator: "live"`) —
    # never a silent zero.
    #
    # It CONSUMES `Queries::SectionDrafts` (the section state) and
    # `Queries::ReportBaseline` (the promise) and `Queries::Theta` (θ per
    # chapter with provenance) — it re-derives none of them. NO WRITE.
    class SectionCoverage
      # The coverage states a promised section is in, by name (L17: the
      # listing's vocabulary is data).
      STATES = %w[accepted bound drafted undrafted retired].freeze

      def initialize(conn:)
        @conn = conn
      end

      def call(quest_id:, user_id:, cap: ContractedOutline::OUTLINE_CAP)
        drafts = SectionDrafts.new(conn: @conn).call(quest_id: quest_id, user_id: user_id)
        outline = ContractedOutline.new(conn: @conn).call(quest_id: quest_id)
        baseline = ReportBaseline.for_quest(@conn, quest_id: quest_id)
        promised_rows = baseline ? ReportBaseline.outline(@conn, baseline).fetch(:sections)
                                      .select { |s| s[:kind] == "question" } : []
        denominator = baseline ? "baseline" : "live"
        promised_rows = outline[:sections].select { |c| c[:kind] == "question" }.map { |c| {address: c[:address], kind: "question", title: c[:title]} } if promised_rows.empty?

        live = drafts[:sections].select { |c| c[:kind] == "question" }
        live_by_address = live.to_h { |c| [c[:address], c] }
        promised_addresses = promised_rows.map { |s| s[:address] }

        rows = promised_rows.map do |s|
          c = live_by_address[s[:address]]
          state = if c.nil?
                    "retired"
                  else
                    state_of(c)
                  end
          {address: s[:address], chapter: s[:address].split(".")[0...-1].join("."),
           title: s[:title], state: state, escalated: c ? c[:escalated] : false,
           revision: c && c[:revision], open_defects: c ? c[:defects_open] : 0}
        end

        # An accepted LIVE section the promise does not carry (appeared since
        # Finalize): visible, never in the one number (R3).
        appeared = live.select { |c| c[:state] == "accepted" && !promised_addresses.include?(c[:address]) }
                       .map { |c| c[:address] }

        chapters = Theta.new(conn: @conn).chapters(quest_id: quest_id).map do |ch|
          addr = ch.fetch(:position).to_s
          mine = rows.select { |r| r[:chapter] == addr }
          accepted = mine.count { |r| r[:state] == "accepted" }
          {address: addr, position: ch.fetch(:position), title: ch.fetch(:title),
           theta: ch.fetch(:theta), set_by: ch.fetch(:set_by), reason: ch.fetch(:reason),
           inherited: ch.fetch(:inherited),
           promised: mine.size, accepted: accepted,
           escalated: mine.select { |r| r[:escalated] }.map { |r| r[:address] },
           sections: mine}
        end

        accepted = rows.count { |r| r[:state] == "accepted" }
        promised = rows.size
        chapter_rows = drafts[:sections].select { |c| c[:kind] == "chapter" }
        open_questions = outline[:sections].filter_map do |c|
          next unless c[:kind] == "question" && c[:chain]

          open = c[:chain].select { |m| m[:state] == "open" }
          unless open.empty?
            {address: c[:address], title: c[:title], open: open.size,
             questions: open.map { |m| "Q#{m[:question_seq]}" }}
          end
        end

        {
          quest_id: quest_id,
          denominator: denominator,
          baseline: baseline && {id: baseline[:id], sha256: baseline[:sha256]},
          promised: promised,
          promised_chapters: chapters.size,
          accepted: accepted,
          coverage: promised.zero? ? 0.0 : (accepted.to_f / promised).round(3),
          percent: promised.zero? ? 0 : (100.0 * accepted / promised).round,
          drafted: rows.count { |r| r[:state] == "drafted" },
          bound: rows.count { |r| r[:state] == "bound" },
          undrafted: rows.count { |r| r[:state] == "undrafted" },
          retired: rows.count { |r| r[:state] == "retired" },
          escalated: rows.count { |r| r[:escalated] },
          appeared: appeared,
          unplaced: drafts[:totals][:unplaced],
          unplaced_keys: drafts[:unplaced].map { |u| u[:key] },
          unplaced_more: drafts[:unplaced_more],
          # Chapter-keyed accepted drafts (I61's three-way identity allows
          # them): exposed SEPARATELY, never in the one number (R3).
          chapter_drafts: {accepted: chapter_rows.count { |c| c[:state] == "accepted" },
                           drafted: chapter_rows.count { |c| c[:state] == "drafted" }},
          # THE MAP (BRIEF §3): the questions whose branch stands beside no chapter
          map: {open: outline[:map][:open]},
          open_questions: open_questions.first(cap),
          open_questions_more: [open_questions.size - cap, 0].max,
          chapters: chapters,
          cap: cap
        }
      end

      private

      # The coverage state of a live cell: accepted > bound > drafted >
      # undrafted (the section reader's precedence; `escalated` rides beside).
      def state_of(cell)
        return "accepted" if cell[:state] == "accepted"
        return "bound" if cell[:state] == "bound"
        return "drafted" if cell[:deliverable]

        "undrafted"
      end
    end
  end
end

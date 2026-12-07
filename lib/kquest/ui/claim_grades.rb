# frozen_string_literal: true

module Kquest
  module Ui
    # The grade VOCABULARY (quest restructure stage 2, I22 `report-view`) —
    # the frozen page-line words every surface renders for a grade, in ONE
    # place (the house's vocabulary pattern: the page renders what the
    # server declares, never its own wording). The GRADE itself is
    # Kquest::Queries::ClaimGrade's (the query is the one reader of the
    # graph; this module only names what it reads). Every key here is a
    # grade there and vice versa — `props` raises on drift.
    #
    # The words are the record's own where the record carries them:
    #   single-source        "closed · one witness — withhold" — [truth-report
    #                        §4.8] item 3 (single-source (withhold)); K12:
    #                        "judgment is withheld".
    #   independent-attested "the burden shifts to the denier" — [truth-report
    #                        §4.8] item 3; K12: multiple attestation "places
    #                        the burden of proof upon those who would argue
    #                        against the authenticity".
    #   circular             "collapse to one" — [truth-report §4.8] item 3.
    #   synthesis            "comparative only" — K106: coherence is "not an
    #                        absolute but a dependent quality".
    #   residual             "recorded, not solved" — the truth quest's own
    #                        `residual-uncertainty` terminal (K225/K247/K253).
    #   established / open   the stage-1 map's own vocabulary (terminal /
    #                        open — the ChapterMap rollup's words).
    module ClaimGrades
      LABEL = {
        "established" => "established",
        "independent-attested" => "independent-attested",
        "single-source" => "single-source",
        "circular" => "circular",
        "synthesis" => "synthesis",
        "residual" => "residual",
        "open" => "open"
      }.freeze

      READING = {
        "established" => "terminal, anchored once — a report of what the anchor says; read the anchor",
        "independent-attested" => "two or more independent channels — the burden shifts to the denier",
        "single-source" => "closed · one witness — withhold",
        "circular" => "the witnesses collapse to one — a declared dependence, not corroboration",
        "synthesis" => "coherence-warranted — comparative only; the rival set is named where one exists",
        "residual" => "recorded, not solved",
        "open" => "not closed — on the queue"
      }.freeze

      # The view's voice — the report's own warrant status, said of the view
      # ([truth-report §8.4]).
      VOICE = "a warranted view of the graph, not a demonstration — every grade below is computed " \
              "from the graph at this instant, and each can be shown wrong by tracing it to its bytes".freeze

      module_function

      # The props shape: the grades in vocabulary order, each with its label
      # and its one-line reading.
      def props
        Kquest::Queries::ClaimGrade::GRADES.map do |g|
          {grade: g, label: LABEL.fetch(g), reading: READING.fetch(g)}
        end
      end

      def labels
        LABEL.dup
      end
    end
  end
end

# frozen_string_literal: true

module Kquest
  module Queries
    # THE ONE PLACE A θ BECOMES A BAND (I47 `theta-replaces-mode`; BRIEF §6
    # L5, §4.2; note-20261207T0018Z §2.1/§2.2).
    #
    # θ is the shape of attention: a trimodal dial on the QUEST (the default)
    # and on any CHAPTER (an override). This object carries BOTH halves of the
    # law — the three values with their two stops, and the table that turns a
    # θ into the round's SHAPE (which phase kind the boundary enters, the
    # effort band, the fan-out ceiling, the traversal order). Nothing else in
    # the tree may map a θ to a kind: the guard vocabulary, the entry routing,
    # the re-open door and the prompt assembler all read THIS table, so the
    # numbers live in exactly one place and a judge who dislikes one moves it
    # here (BRIEF §6 L5's conservation law is the reason the fan-out is a
    # CEILING, never a quota: `fan_out × effort_per_question ≈ const` is the
    # agent's own trade inside one context window).
    #
    # The kinds do not move (note §2.2's two-step ruling): `depth` → the base's
    # `corroborate`, `balanced` → `settle`, `breadth` → `explore`. Collapsing
    # them is V4's, so `ck_phases_kind` is untouched by this iteration.
    #
    # A CHAPTER'S θ IS A DERIVATION, NEVER A STORED COPY: `chapters.theta`
    # stays NULL until someone sets an override, and an unset chapter reports
    # the QUEST's value with `inherited: true` and the quest row's provenance.
    # Nothing is written to `chapters` here — the resolution is read-only
    # (AC2).
    class Theta
      # The dial and the terminus axis (the two CHECKs are their source of
      # truth in the database; these lists are the reader's vocabulary and the
      # refusal's teaching line).
      THETAS = %w[depth balanced breadth].freeze
      STOPS = %w[scope-complete churn].freeze

      # §S3's table, stated ONCE. `order` is prose because it is an
      # instruction the agent reads; the numbers and the effort word are the
      # facts the composed prompt, the boundary state and the re-open door all
      # quote.
      # `stance:` is the θ's PREFERENCE for how a proposal DECOMPOSES its
      # mover (note §2.4, amended by BRIEF §6 L23 as amended — I59 `rivals`):
      # the preference names ONE decomposition stance — depth → refinement,
      # breadth → aspect, balanced is the agent's recorded choice between the
      # two — and `rival` appears in NONE of the three strings, because a
      # rival is a SEPARATE concern from the θ's preference (its own proposal
      # at every θ, counted never owed — the statement beside this table is
      # the ONE owner of that teaching). It is a preference, never a gate:
      # nothing refuses on θ, and this cell is the ONE owner of the
      # preference (the briefing's `STANCE:` line renders it, the AC reads
      # it, and a mutation of one cell moves the line — so the prompt cannot
      # drift from the table). The prose beside each vocabulary ("strictly
      # narrower", "same granularity") is part of the cell for the same
      # reason: it is what the operator reads.
      BAND = {
        "depth" => {kind: "corroborate", effort: "full", fan_out: 1,
                    order: "DFS (descend until the question's paths terminate, then unwind)",
                    stance: "refinement (strictly narrower — a descent that cuts its mover's " \
                            "question into the part that still has to be answered)"},
        "balanced" => {kind: "settle", effort: "full", fan_out: 2,
                       order: "mixed (descend when the question is load-bearing for its parent's " \
                              "acceptance, fan out when its uncertainty is high — record one line of why)",
                       stance: "aspect + refinement (your recorded choice between the two — say in " \
                               "the reason how the new row stands to its mover)"},
        "breadth" => {kind: "explore", effort: "light", fan_out: 4,
                      order: "BFS (level-wise: siblings before descendants)",
                      stance: "aspect (the same granularity, another face of the mover's question)"}
      }.freeze

      # THE RIVAL STATEMENT (I59 `rivals`, §S1.2) — the ONE owner of the rival
      # teaching, beside `BAND` in the same file: the briefing's `stance_line`
      # renders it as a second `RIVAL:` line, and nothing else in the tree
      # restates it (the grep gate proves that). Rival is θ-INDEPENDENT — a
      # fourth `:rival` cell would make it a preference per θ, which L23 as
      # amended refuses.
      RIVAL_STATEMENT = "a rival is its own proposal at every θ — an alternative reading of the " \
                        "question, staged with expansion=rival and disposed on its own; propose a " \
                        "question and, where a rival reading exists, the rival too (up to three " \
                        "proposals per turn); never required and never owed: questions with no " \
                        "rival are counted, never refused".freeze

      def initialize(conn:)
        @conn = conn
      end

      # The quest's own values: θ, who set it and why, and the terminus axis.
      def quest(quest_id:)
        row = @conn[:quests].where(id: quest_id).first
        raise Kquest::Engine::Error, "quest #{quest_id} not found" unless row

        {theta: row.fetch(:theta), set_by: row.fetch(:theta_set_by),
         reason: row.fetch(:theta_reason), stop: row.fetch(:stop)}
      end

      # One row per chapter, position order, each carrying the RESOLVED θ —
      # the chapter's own override, else the quest's — with `inherited`
      # telling the reader which it was. `set_by`/`reason` follow the
      # resolution: the quest's provenance rides an inherited chapter (the
      # value IS the quest's), the chapter's own rides an override.
      # EXCL BY DEFAULT (§S2 row 14): `include_proposed: false` means every
      # accepted-scope caller is right without asking — the work prompt's
      # override lines, the outline, the map. The briefing's surface may pass
      # `true`, because the briefing is where staged rows live.
      def chapters(quest_id:, include_proposed: false)
        quest_row = quest(quest_id:)
        scope = @conn[:chapters].where(quest_id: quest_id)
        scope = scope.exclude(state: "proposed") unless include_proposed
        scope.order(:position).map do |c|
          own = c[:theta]
          {id: c.fetch(:id), position: c.fetch(:position), title: c.fetch(:title),
           theta: own || quest_row.fetch(:theta),
           set_by: own ? c[:theta_set_by] : quest_row.fetch(:set_by),
           reason: own ? c[:theta_reason] : quest_row.fetch(:reason),
           inherited: own.nil?}
        end
      end

      # The shape a θ selects. An unknown θ is a TEACHING refusal — the three
      # admitted values are named, never a silent fall-through to a default.
      def band(theta)
        BAND.fetch(theta.to_s) do
          raise Kquest::Engine::Error,
                "unknown theta #{theta.inspect} — the dial admits #{THETAS.join(', ')} " \
                "(ck_quests_theta / ck_chapters_theta); a θ is the shape of attention, " \
                "never a free-form label"
        end
      end

      # The phase kind θ's band enters (the only reader of BAND[:kind]).
      def kind_for(theta) = band(theta).fetch(:kind)

      # The assembled set a prompt/guard read: the quest's θ and stop with the
      # band already resolved.
      def values(quest_id:)
        quest_row = quest(quest_id:)
        {theta: quest_row.fetch(:theta), stop: quest_row.fetch(:stop),
         band: band(quest_row.fetch(:theta))}
      end
    end
  end
end

# frozen_string_literal: true

module Kquest
  module Queries
    # The parity reads (I14 Part 5.6 / I05 §5 — T-GATE): the `status` field
    # set (aggregates over the SAME law views any phase gate sweeps:
    # v_claim_closure, v_decompose_remaining, v_frontier_mass, v_frontier_open)
    # and the `quest_status` fields (quest state, phase display, writer, the
    # three DERIVED budget lines). EXACTLY the §5 parity fields, no decorative
    # additions — check-coverage.sh machine-checks the parity block 1:1 both
    # directions.
    class StatusSnapshot
      def initialize(conn:)
        @conn = conn
      end

      # The FOUR ZEROS' predicates, defined ONCE (I30 `remediate`, I01 DR-32;
      # the fourth joined by I60 `first-try-tools` — D3, operator ruling (b):
      # the parent-count law enforces IN THE SWEEP, routed exactly like the
      # other three, exempt on the same kinds). The `status` counts and the
      # remediate prompt's VIOLATIONS lists read the SAME datasets over
      # v_claim_closure — the prompt and the gate cannot disagree about which
      # claims a zero names. The first three predicates are byte-identical to
      # the landed ones; the fourth reads the kind through an EXISTS over
      # claim_derivations inside the ONE hash (the view carries
      # derives_from_count but no kind — no view change, no third migration).
      ZERO_PREDICATES = {
        bare_claims: ->(closure) { closure.where(bare: true) },
        unreferenced: ->(closure) { closure.where(Sequel.lit("evidence_count = 0")) },
        dual_arm_claims: ->(closure) { closure.where(Sequel.lit("has_terminal AND derives_from_count > 0")) },
        under_parented: ->(closure) {
          closure.where(Sequel.lit("derives_from_count < 2 AND EXISTS (SELECT 1 FROM claim_derivations cd " \
                                   "WHERE cd.claim_id = v_claim_closure.claim_id " \
                                   "AND cd.kind IN ('synthesis', 'accumulation'))"))
        }
      }.freeze

      # {zero => dataset} for one quest's claims — the ONE definition of the
      # three zeros' membership.
      def zero_sets(quest_id:)
        closure = @conn[:v_claim_closure].where(quest_id: quest_id)
        ZERO_PREDICATES.transform_values { |predicate| predicate.call(closure) }
      end

      # The zeros NAMED (I01 DR-32): per zero, its count and the first `cap`
      # claim quest_seqs in quest_seq order — the remediate prompt's
      # VIOLATIONS block renders them by K-name with the honest (+N more);
      # the counts are the STATUS line's own (zero_sets).
      def zero_violations(quest_id:, cap:)
        zero_sets(quest_id: quest_id).to_h do |zero, set|
          [zero, {count: set.count, seqs: set.order(:quest_seq).limit(cap).select_map(:quest_seq)}]
        end
      end

      # The `status` dashboard: the eight frozen fields + the fourth zero
      # (I60 D3 — the ninth field, routed exactly like the other three).
      def status_fields(user_id:, quest_id:)
        claims = @conn[:claims].where(user_id: user_id, quest_id: quest_id).count
        evidence = @conn[:evidence].where(user_id: user_id, quest_id: quest_id).count
        sets = zero_sets(quest_id: quest_id)
        bare = sets.fetch(:bare_claims).count
        unreferenced = sets.fetch(:unreferenced).count
        dual_arm = sets.fetch(:dual_arm_claims).count
        under_parented = sets.fetch(:under_parented).count
        decompose_remaining =
          @conn[:v_decompose_remaining].where(quest_id: quest_id).get(:unmined_citable) || 0
        mass_row = @conn[:v_frontier_mass].where(quest_id: quest_id).first
        {
          claims: claims, evidence: evidence,
          decompose_remaining: decompose_remaining,
          frontier_open: mass_row ? mass_row.fetch(:open_entries) : 0,
          frontier_mass: mass_row ? mass_row.fetch(:mass) : 0,
          bare_claims: bare, unreferenced: unreferenced, dual_arm_claims: dual_arm,
          under_parented: under_parented
        }
      end

      # The `quest_status` lines: the three budget lines are DERIVED (L10 —
      # the ledger is the counter, never a stored value):
      #   web_calls — the quest's tool_calls rows with tool IN
      #               ('web_search','web_fetch','agenda_stage') AND ok (each
      #               web call IS a tool call — exact counting; a refused
      #               call made no wire call and does not count; a wire fetch
      #               is a web call — the I18 PH0-1 three-name predicate);
      #   tokens    — the quest's usage_events rollup vs quests.token_budget;
      #   spend_usd — the quest's usage_events cost rollup vs
      #               quests.spend_budget_usd.
      def quest_fields(user_id:, quest_id:, session_id:)
        quest = @conn[:quests].where(id: quest_id, user_id: user_id).first
        raise Kquest::Engine::Error, "quest #{quest_id} not found" unless quest

        phase = @conn[:phases]
                .join(:sessions, Sequel[:sessions][:phase_id] => Sequel[:phases][:id])
                .where(Sequel[:sessions][:id] => session_id).first
        web_used = @conn[:tool_calls]
                   .where(quest_id: quest_id, ok: true)
                   .where(Sequel[:tool] => %w[web_search web_fetch agenda_stage]).count
        tokens_used = @conn[:usage_events].where(quest_id: quest_id)
                                          .sum(Sequel.lit("input_tokens + output_tokens + " \
                                                          "cache_read_tokens + cache_write_tokens")) || 0
        spend_used = @conn[:usage_events].where(quest_id: quest_id)
                                         .sum(:cost_usd) || BigDecimal("0")
        {
          quest: quest.fetch(:state),
          phase: phase ? "#{phase.fetch(:kind)}(#{phase.fetch(:round_no)}/#{phase.fetch(:attempt_no)})" : nil,
          writer: "session/#{session_id.to_s[0, 4]}",
          web_used: web_used, web_cap: quest.fetch(:web_call_budget),
          tokens_used: tokens_used, tokens_cap: quest.fetch(:token_budget),
          spend_used: BigDecimal(spend_used.to_s), spend_cap: quest.fetch(:spend_budget_usd)
        }
      end

      # The SESSIONLESS parity variant (I17 Part 0.3, the F6 extraction): the
      # three budget lines + quest state derived with NO session-bearing
      # query — the SQL shape quest_show.rb#derived_fields carried, extracted
      # VERBATIM (no second SQL copy; the I14 composed-constants law). The
      # optional session kwarg preserves the landed viewer degradation
      # (phase/writer from the latest session when one exists — the quest
      # view's behavior byte-preserved); the console composes without it.
      # Both callers render through the SHARED QuestStatus.line —
      # byte-faithfulness by construction.
      def self.quest_fields_sessionless(conn, quest_id:, session: nil)
        quest = conn[:quests].where(id: quest_id).first
        raise Kquest::Engine::Error, "quest #{quest_id} not found" unless quest

        phase = session && conn[:phases].where(id: session[:phase_id]).first
        spend_used = conn[:usage_events].where(quest_id: quest_id).sum(:cost_usd) || BigDecimal("0")
        {
          quest: quest.fetch(:state),
          phase: phase && "#{phase.fetch(:kind)}(#{phase.fetch(:round_no)}/#{phase.fetch(:attempt_no)})",
          writer: session && "session/#{session[:id].to_s[0, 4]}",
          web_used: conn[:tool_calls].where(quest_id: quest_id, ok: true)
                                     .where(Sequel[:tool_calls][:tool] => %w[web_search web_fetch agenda_stage]).count,
          web_cap: quest.fetch(:web_call_budget),
          tokens_used: conn[:usage_events].where(quest_id: quest_id)
                                          .sum(Sequel.lit("input_tokens + output_tokens + " \
                                                          "cache_read_tokens + cache_write_tokens")) || 0,
          tokens_cap: quest.fetch(:token_budget),
          spend_used: BigDecimal(spend_used.to_s),
          spend_cap: quest.fetch(:spend_budget_usd)
        }
      end
    end
  end
end

# frozen_string_literal: true

module Kquest
  module Queries
    # The console rail's live per-phase counters (U16, 2026-12-06): ONE reader
    # over the ledger for the numbers that change DURING a phase — its tool
    # calls, the session's peak context tokens, and the provider's usable
    # window (the SR-15 formula: context_window − max_tokens when it fits).
    # The SSE projector and the console page both call this class, so the
    # streamed reading and the load-time snapshot cannot disagree. Read-only,
    # no writes, no publishes.
    class PhaseLiveCounts
      # The SR-02 web-call predicate (the I18 PH0-1 three names): each web
      # call IS a tool call; a refused call made no wire call and does not
      # count.
      WEB_TOOL_NAMES = %w[web_search web_fetch agenda_stage].freeze

      # The four token legs (+ reasoning) the console rail displays — ONE
      # spelling shared by the projector's cumulative mirror and the page's
      # load-time snapshot. The quest token budget sums all four legs
      # (StatusSnapshot), so these are display, never a second budget.
      USAGE_LEGS = %w[input_tokens output_tokens cache_read_tokens
                      cache_write_tokens reasoning_tokens].freeze

      def initialize(conn:)
        @conn = conn
      end

      # {phase_id => {tool_calls:, context_peak:, context_window:, model:, turns:}}
      # for one quest. `model` and `turns` read the phase's LATEST session —
      # the turn cap is a per-session bound, so its numerator must be that
      # session's, not the phase's sum across re-launches.
      def for_quest(quest_id)
        tools = tool_calls_by_session(quest_id)
        peaks = peak_by_session(quest_id)
        latest = latest_session_by_phase(quest_id)
        windows = window_by_model(latest.transform_values { |s| s[:model] })
        turns = llm_calls_by_session(quest_id)
        @conn[:phases].where(quest_id: quest_id).select_map(:id).to_h do |id|
          session = latest[id]
          [id, {session_id: session && session[:id],
                tool_calls: session ? (tools[session[:id]] || 0) : 0,
                context_peak: session && peaks[session[:id]],
                context_window: windows[id],
                model: session && session[:model],
                session_started_at: session && session[:started_at],
                turns: session ? (turns[session[:id]] || 0) : 0}]
        end
      end

      def for_phase(phase_id)
        quest_id = @conn[:phases].where(id: phase_id).get(:quest_id)
        return {} unless quest_id

        for_quest(quest_id).fetch(phase_id, {tool_calls: 0, turns: 0})
      end

      def web_calls_used(quest_id)
        @conn[:tool_calls].where(quest_id: quest_id, ok: true)
             .where(Sequel[:tool_calls][:tool] => WEB_TOOL_NAMES)
             .count
      end

      # The quest's per-leg token totals (all usage_events) + the cost rollup.
      def usage_totals(quest_id)
        sums = USAGE_LEGS.map { |leg| Sequel.lit("COALESCE(SUM(#{leg}), 0) AS #{leg}") }
        sums << Sequel.lit("COALESCE(SUM(cost_usd), 0) AS cost_usd")
        row = @conn[:usage_events].where(quest_id: quest_id).select(*sums).first || {}
        USAGE_LEGS.to_h { |leg| [leg, row[leg.to_sym].to_i] }
             .merge("cost_usd" => row.fetch(:cost_usd, BigDecimal("0")).to_s("F"))
      end

      private

      # PER SESSION, not per phase (operator, 2026-12-06: the rail's other
      # numbers are the current session's, so a phase-wide sum across banked
      # attempts read as a naked total). The latest session owns the count.
      def tool_calls_by_session(quest_id)
        @conn[:tool_calls]
             .join(:sessions, id: Sequel[:tool_calls][:session_id])
             .where(Sequel[:sessions][:quest_id] => quest_id)
             .group(Sequel[:tool_calls][:session_id])
             .select(Sequel[:tool_calls][:session_id], Sequel.lit("count(*) AS n"))
             .to_hash(:session_id, :n)
      end

      # PER SESSION (operator, 2026-12-06): the rail's context bar must reset
      # with a fresh context window. Grouped by phase it reported the phase's
      # historical max, so a brand-new session showed the previous one's peak
      # while turns/tool calls (session-scoped) had already reset.
      def peak_by_session(quest_id)
        @conn[:sessions].where(quest_id: quest_id)
             .exclude(context_tokens_peak: nil)
             .select_map(%i[id context_tokens_peak])
             .to_h
      end

      # The latest session names the phase (the console's `model` label), its
      # window, and the turn counter's scope — the same resolution the SR-15
      # fraction uses (phase_runner#context_window_fraction).
      def latest_session_by_phase(quest_id)
        rows = @conn[:sessions].where(quest_id: quest_id)
                    .order(Sequel.desc(:started_at))
                    .select(:id, :phase_id, :model, :started_at).all
        rows.each_with_object({}) do |row, acc|
          acc[row.fetch(:phase_id)] ||= {id: row.fetch(:id), model: row.fetch(:model),
                                         started_at: row.fetch(:started_at)}
        end
      end

      # One llm usage row per completion, failures included (SpendRecorder's
      # gem invariant: exactly one on_completion_end XOR on_completion_error);
      # one completion per loop turn. So a session's llm-row count IS the
      # driver's `@turns` — the number the turn cap bounds. Embedding rows are
      # a different workload and are excluded.
      def llm_calls_by_session(quest_id)
        @conn[:usage_events]
             .join(:sessions, id: Sequel[:usage_events][:session_id])
             .where(Sequel[:sessions][:quest_id] => quest_id,
                    Sequel[:usage_events][:kind] => "llm")
             .group(Sequel[:usage_events][:session_id])
             .select(Sequel[:usage_events][:session_id], Sequel.lit("count(*) AS n"))
             .to_hash(:session_id, :n)
      end

      def window_by_model(models_by_phase)
        return {} if models_by_phase.empty?

        providers = @conn[:llm_providers]
                        .where(model_id: models_by_phase.values.uniq)
                        .all.to_h { |p| [p.fetch(:model_id), p] }
        models_by_phase.transform_values { |model| usable_window(providers[model]) }
      end

      def usable_window(provider)
        return nil unless provider

        cw = provider.fetch(:context_window).to_i
        mt = provider[:max_tokens]
        window = cw - (mt && mt < cw ? mt : 0)
        window.positive? ? window : nil
      end
    end
  end
end

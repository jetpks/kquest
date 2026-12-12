# frozen_string_literal: true

module Quest
  module Actions
    # GET /quests/:quest_id/console — THE STEERING CONSOLE (I17 Part 1 / I08
    # §4 row 6): the snapshot rail (the sessionless budget derivations + the
    # status_fields knowledge counts + the phase's LIVE counters — U16,
    # 2026-12-06: the `quest_status:` parity block is NO LONGER rendered here;
    # Quest View still composes it through the shared QuestStatus.line), the menus
    # (Part 0.2's pure derivation — presented, never enforced), the
    # routing-map editor data (ladder_passes rows cited per model, reviewable
    # — never a blocker, I07 DR-06), the printed routing table (I68
    # `router-cutover` D11: the law is CODE — the SAME renderer `rake
    # routing:table` runs, never a second copy) and the stop_rules rows WITH
    # their constant defaults and the quest's EFFECTIVE value/threshold/mode
    # (from `Kquest::Routing::State.build` at the latest boundary phase — the
    # ONE builder's landed precedence), the capped steering history, the mute rows for THIS
    # quest (key/provenance — who/why), the open operator session state, and
    # the read-only live view on the I15 FROZEN stream URL (the shared
    # EventFeed). While `active` the page renders the live view + the landed
    # pause button ONLY — the client renders every steering control DISABLED
    # from state (the disablement is structural, I08 §5.2). The ?alert=
    # param pre-loads the adjudication pointer. OWNER-gated (Part 0.1 — 404
    # non-owner BEFORE any prop assembly; the I16 read surfaces keep
    # visible_quest?). Listings cap through CappedListing (surface console —
    # L15: "showing N of M", never silent truncation).
    class ConsoleIndex < Kquest::Action
      include Kquest::Deps["db.gateway"]

      def handle(req, res)
        user = current_user(req)
        require_login(req, res)

        quest_id = req.params[:quest_id]
        quest = Kquest::Ui::OperatorWrite.owner_quest!(conn, user_id: user.id, quest_id: quest_id)
        return halt_not_found(res) unless quest

        render_inertia(req, res, "Quests/Console", props: props(quest, user.id, req.params[:alert]))
      end

      private

      def conn = gateway.connection

      def props(quest, user_id, alert_param)
        qid = quest.fetch(:id)
        stop_rules = Kquest::Routing::StopRules.rows # I68: the retired table's rows, as code
        phase = latest_phase(qid)
        # The quest's EFFECTIVE stop-rule values (AC15): value/threshold/mode
        # come from the ONE builder's State at the latest boundary phase —
        # the same precedence the sweep runs (process override → the quest
        # budget column → the constant default → the engine/tool line).
        routing_state = Kquest::Routing::State.build(conn: conn, quest: quest, phase: phase)
        session = Kquest::Ui::OperatorWrite.current_session(conn, quest_id: qid)
        {
          quest: quest_props(quest),
          # NOTE (U16, 2026-12-06): the console NO LONGER renders the shared
          # `quest_status:` parity line — the State rail carries the same
          # information labelled (kind/round/attempt/status, model, context,
          # timing, tool calls). The composition law itself is untouched: the
          # Quest View still renders `QuestStatus.line`.
          # The snapshot rail (2026-11-27 UI revamp): the server-truth load
          # state for the console's derived signals — budget lines (the L10
          # derivations, composed from the SAME sessionless parity query —
          # one law, no second SQL copy) + the status_fields knowledge counts
          # + the latest phase. The live stream (spend.tick, phase.state,
          # frontier.mass) updates these client-side from the load values.
          snapshot: snapshot_props(quest, user_id, phase),
          menus: Kquest::Ui::ConsoleMenus.derive(
            quest: quest,
            latest_note: latest_orchestrator_note(qid),
            latest_phase: phase,
            alert_param: alert_param,
            stop_rules: stop_rules
          )[:menus],
          alert_param: alert_param,
          # THE COVERAGE PROP (I65 `ladder-assembly` §S2.9/D11): the ONE
          # payload from Queries::SectionCoverage — the page renders it and
          # derives nothing (I49's rule: one reader, many presentations).
          coverage: Kquest::Queries::SectionCoverage.new(conn: conn)
                                               .call(quest_id: qid, user_id: user_id),
          ladder_passes: capped_ladder(qid, user_id),
          # THE PRINTED TABLE (I68 D11): one source, the renderer the rake task
          # runs — the page renders it (L17: a listing surface with an ordering
          # and a cap), the README prints it; neither re-derives the law.
          # I70 `console-compose` D6: the instance is the SHARED cached
          # inventory (the classes are a pure function of RULES — the output
          # is byte-identical; the rake keeps its FRESH derivation).
          routing_table: Kquest::Routing::Table.render(
            inventory: Kquest::Routing::Inventory.cached
          ),
          stop_rules: stop_rules.map { |r| stop_rule_props(r, routing_state) },
          # The re-open control's server props (I47 `theta-replaces-mode`): the
          # quest's θ and the work kind its BAND re-opens onto (BRIEF §6 L5,
          # §4.1; OperatorWrite.reopen_kind_for reads the ONE band table) — θ
          # outside the dial yields a nil kind and the control says so; the page
          # never picks.
          reopen: {theta: quest.fetch(:theta),
                   kind: Kquest::Ui::OperatorWrite.reopen_kind_for(quest.fetch(:theta))},
          lifecycle: capped_lifecycle(qid, user_id),
          mutes: capped_mutes(qid, user_id),
          # THE PROPOSALS (I59 `rivals` §S1.6; ENTRY 3's amendment — proposed
          # questions reviewable and disposable while the quest is active):
          # the staged rows from the ONE read (`ContractedOutline#staged`, the
          # chapters in position order then the questions by alias) and the
          # TOTAL from the ONE count reader (I56 — the outline never counts).
          # The door is the console's own disposal door (the carve-out's
          # audited arm), never a JSON side-channel.
          proposals: proposals_props(qid),
          session: session_props(session),
          # The I06 RepairSession panel (Lane B): the open session's transcript
          # (the session-keyed reader, REUSED — BriefingTranscript.for_session)
          # and the repair preview (Lane A's ONE dry-run reader through
          # OperatorWrite.repair_preview). Both are computed ONLY for an open
          # session — the panel renders under the console then; the preview is
          # the end-and-resume area's load state and the preview DOOR is its
          # live refresh.
          session_transcript: session_transcript(session),
          # I70 `console-compose` D5: the panel's preview is derived from the
          # routing state THIS page already built (one State.build per GET —
          # the panel reads the console's boundary, never a second build).
          repair_preview: session && Kquest::Ui::OperatorWrite.repair_preview(
            conn, quest_id: qid, state: routing_state
          ),
          stream_url: "/quests/#{qid}/stream",
          view_url: "/quests/#{qid}",
          briefing_url: "/quests/#{qid}/briefing"
        }
      end

      def quest_props(quest)
        {
          id: quest.fetch(:id), topic: quest.fetch(:topic), state: quest.fetch(:state),
          web_call_budget: quest.fetch(:web_call_budget),
          token_budget: quest.fetch(:token_budget),
          spend_budget_usd: quest.fetch(:spend_budget_usd).to_s("F"),
          process_config: quest.fetch(:process_config),
          model_config: quest.fetch(:model_config),
          theta: quest.fetch(:theta),
          stop: quest.fetch(:stop)
        }
      end

      def snapshot_props(quest, user_id, phase)
        qid = quest.fetch(:id)
        budget = Kquest::Queries::StatusSnapshot.quest_fields_sessionless(
          conn, quest_id: qid
        )
        fields = Kquest::Queries::StatusSnapshot.new(conn: conn)
                                      .status_fields(user_id: user_id, quest_id: qid)
        live = Kquest::Queries::PhaseLiveCounts.new(conn: conn)
        {
          web_calls_used: budget.fetch(:web_used), web_call_budget: budget.fetch(:web_cap),
          tokens_used: budget.fetch(:tokens_used), token_budget: budget.fetch(:tokens_cap),
          spend_used_usd: budget.fetch(:spend_used).to_s("F"),
          spend_budget_usd: budget.fetch(:spend_cap).to_s("F"),
          # The four token legs (U16) — cumulative, display-only; the budget
          # line above stays the SR-03 sum (both from ONE reader, never a
          # second SQL copy).
          token_legs: live.usage_totals(qid),
          # The hidden caps that bound a quest (U16): the per-session turn
          # backstop (I04 DR-14, default 128) and SR-01's phase cap (200 by
          # default) with the quest's phases launched so far.
          caps: caps(quest),
          claims: fields.fetch(:claims), evidence: fields.fetch(:evidence),
          bare_claims: fields.fetch(:bare_claims), unreferenced: fields.fetch(:unreferenced),
          dual_arm_claims: fields.fetch(:dual_arm_claims),
          frontier_open: fields.fetch(:frontier_open), frontier_mass: fields.fetch(:frontier_mass),
          decompose_remaining: fields.fetch(:decompose_remaining),
          phase: phase && phase_props(phase, live)
        }
      end

      def caps(quest)
        process = quest.fetch(:process_config) || {}
        phase_cap = process["quest.max_phases"] ||
                    Kquest::Routing::StopRules.default(config_key: "quest.max_phases") ||
                    200
        {turns: (process["phase.max_turns"] ||
                 Kquest::Orchestrator::PhaseContract::DEFAULT_MAX_TURNS).to_i,
         phases: phase_cap.to_i,
         phases_used: conn[:phases].where(quest_id: quest.fetch(:id)).count}
      end

      def phase_props(phase, live)
        info = live.for_phase(phase.fetch(:id))
        {kind: phase.fetch(:kind), round_no: phase.fetch(:round_no),
         attempt_no: phase.fetch(:attempt_no), state: phase.fetch(:state),
         started_at: phase[:started_at]&.iso8601,
         model: info[:model],
         session_id: info[:session_id],
         session_started_at: info[:session_started_at]&.iso8601,
         turns: info[:turns].to_i,
         tool_calls: info[:tool_calls].to_i,
         context_tokens: info[:context_peak],
         context_window: info[:context_window]}
      end

      def stop_rule_props(row, state)
        # The quest's EFFECTIVE values (AC15): matched by rule_id against the
        # State's stop rules (the builder answers one StopRule per ROWS row,
        # so the match is total; the nil-guards are the honest rendering for
        # a row the State could not resolve — the page shows "—").
        effective = state.stop_rules.find { |sr| sr.rule_id == row[:rule_id] }
        {rule_id: row[:rule_id], scope: row[:scope], metric: row[:metric],
         default: row[:default].to_s("F"), operator: row[:operator], action: row[:action],
         config_key: row[:config_key],
         value: number_text(effective&.value),
         threshold: number_text(effective&.threshold),
         mode: effective&.mode}
      end

      # The operator-facing rendering of a routing number: a BigDecimal rides
      # as the landed fixed-point string (the numeric-column precedent — spend
      # rides as string); anything else as its own to_s. nil stays nil (the
      # 0 = OFF budget line's threshold — the page shows "-").
      def number_text(v)
        return nil if v.nil?

        v.is_a?(BigDecimal) ? v.to_s("F") : v.to_s
      end

      def session_props(session)
        return nil unless session

        {id: session.fetch(:id), model: session.fetch(:model),
         started_at: session.fetch(:started_at).iso8601, phase_id: session.fetch(:phase_id)}
      end

      # The Proposals payload (I59 §S1.6): the staged rows from the ONE read
      # and the total from the ONE count reader (I56 — `ContractedOutline`
      # lists, `StagedProposals` counts; `rows.size + more` equals the count
      # by construction, which the props proof asserts). The door is the
      # console's own — the carve-out's audited arm behind it (§S1.7).
      def proposals_props(quest_id)
        staged = Kquest::Queries::ContractedOutline.new(conn: conn).staged(quest_id: quest_id)
        {staged: staged.fetch(:rows), more: staged.fetch(:more),
         total: Kquest::Queries::StagedProposals.new(conn: conn).count(quest_id: quest_id),
         door: "/quests/#{quest_id}/console/proposals/dispose"}
      end

      # The RepairSession panel's transcript: the open session's ledger blob
      # through the SAME reader the briefing page composes (one mapping law,
      # never a second copy of transcript bytes). No session → the honest
      # empty transcript.
      def session_transcript(session)
        return {lines: [], omitted: 0} unless session

        Kquest::Ui::BriefingTranscript.for_session(conn, session)
      end

      # The menus' durable-state inputs: the latest ORCHESTRATOR-actor note
      # (the PROCESS_STOP tokens are the runner's loud_note output; the
      # operator's own door notes carry no trigger tokens) + the latest
      # phase row.
      def latest_orchestrator_note(quest_id)
        row = conn[:quest_lifecycle_events].where(quest_id: quest_id, actor: "orchestrator")
                                           .order(Sequel.desc(:occurred_at), Sequel.desc(:id))
                                           .first
        row && row.fetch(:note)
      end

      def latest_phase(quest_id)
        conn[:phases].where(quest_id: quest_id)
                     .order(Sequel.desc(:created_at), Sequel.desc(:id)).first
      end

      # The listings (L15): the surface's cap row + telemetry, "showing N of
      # M" carried to the page from the returned fields.
      def capped_ladder(quest_id, user_id)
        Kquest::Ui::CappedListing.call(
          conn, conn[:ladder_passes],
          surface: "console", user_id: user_id, quest_id: quest_id,
          order: [Sequel.desc(:passed_at), Sequel.desc(:id)]
        )
      end

      def capped_lifecycle(quest_id, user_id)
        Kquest::Ui::CappedListing.call(
          conn, conn[:quest_lifecycle_events].where(quest_id: quest_id),
          surface: "console", user_id: user_id, quest_id: quest_id,
          order: [Sequel.desc(:occurred_at), Sequel.desc(:id)]
        )
      end

      def capped_mutes(quest_id, user_id)
        Kquest::Ui::CappedListing.call(
          conn, conn[:tool_config].where(Sequel.like(:key, "alerts.mute.#{quest_id}.%")),
          surface: "console", user_id: user_id, quest_id: quest_id,
          order: [Sequel.asc(:key)]
        )
      end
    end
  end
end

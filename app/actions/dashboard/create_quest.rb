# frozen_string_literal: true

module Kquest
  module Actions
    module Dashboard
      # POST /quests — CREATE QUEST (I16 Part 3; U18, 2026-12-06): the
      # one-submit create door. The topic (a textarea on the new-quest page) +
      # budgets + routing map + θ + `stop` become a `quests` row — state
      # `active`, provenance `fresh`, process_config/model_config from the
      # form's routing map, `theta` = the shape of attention this quest runs at
      # and `stop` = what ends it when nothing is owed (I47
      # `theta-replaces-mode`; BRIEF §6 L5/L6, §4.1 — θ is selected at the door
      # that opens the briefing) — each validated against the LIVE
      # `ck_quests_theta` / `ck_quests_stop` catalog, never a Ruby list; a blank
      # is the column's own default (`balanced` / `scope-complete`), and
      # `theta_set_by` records that the operator set it.
      #
      # The operator's 2026-12-06 ruling (U18): ONE form submission must land
      # in a LIVE briefing. After the row is inserted the composed half opens
      # the briefing session through the LANDED launch gate
      # (`OperatorWrite.open_session!` — the operator seizes the write gate,
      # the decompose round-1 mint per I01 DR-13) and redirects into
      # `/quests/:id/briefing`. A session that cannot open (a live holder, a
      # missing model) never loses the row: it flashes the refusal and lands
      # on the quest view, where the briefing door is.
      class CreateQuest < Kquest::Action
        include Kquest::Deps["db.gateway"]

        def handle(req, res)
          user = current_user(req)
          require_login(req, res)

          errors = []
          topic = req.params[:topic].to_s.strip
          errors << "topic is required" if topic.empty?

          web_call_budget = budget(req.params[:web_call_budget], "web_call_budget", errors)
          token_budget = budget(req.params[:token_budget], "token_budget", errors)
          spend_budget_usd = spend_budget(req.params[:spend_budget_usd], errors)
          model_config = config_param(req.params[:model_config], "model_config", errors)
          process_config = config_param(req.params[:process_config], "process_config", errors)
          theta = theta_param(req.params[:theta], errors)
          stop = stop_param(req.params[:stop], errors)

          return halt_unprocessable(res, errors) unless errors.empty?

          # THE DOOR MINTS THE QUEST'S NAME (I52 `report-identity` §S6.1):
          # `quests.handle` is NOT NULL because the blob layout needs a printable
          # PARENT (`reports/quest-<b58>/…`), and base58 has no SQL encoder — so
          # the mint is Ruby's and rides the name-collision retry loop. The uuid
          # PK is untouched: the block returns the id its insert produced, and
          # nothing downstream re-reads the quest by anything else (§AC6).
          quest_id = Kquest::Identity.with_minted_handle(conn, relation: :quests,
                                                               type: :quest) do |handle|
            conn[:quests].insert(
              handle: handle,
              user_id: user.id, topic: topic, state: "active", provenance_kind: "fresh",
              web_call_budget: web_call_budget, token_budget: token_budget,
              spend_budget_usd: spend_budget_usd, theta: theta, stop: stop,
              theta_set_by: "operator",
              model_config: Sequel.lit("?::jsonb", JSON.generate(model_config)),
              process_config: Sequel.lit("?::jsonb", JSON.generate(process_config))
            )
          end
          quest = conn[:quests].where(id: quest_id).first
          begin
            # purpose "briefing" — a CONVERSATION (BriefingState::CONVERSATIONS): the launcher summons, the runner serves.
            Kquest::Ui::OperatorWrite.open_session!(
              conn, user: {id: user.id, username: user.username}, quest: quest,
              purpose: "briefing"
            )
          rescue Kquest::Engine::Error => e
            # The row survives a refused session (the write gate may be held,
            # or no model is configured for decompose). Name the failure and
            # land on the quest view — never a bare 422 to a full-page POST.
            return redirect_with_flash(
              res, "/quests/#{quest_id}",
              alert: "the quest was created, but the briefing session did not open — #{e.message}"
            )
          end

          redirect_with_flash(res, "/quests/#{quest_id}/briefing",
                              notice: "Quest created — the briefing session is open; tell the agent what you are after.")
        end

        private

        def conn = gateway.connection

        def budget(raw, name, errors)
          value = Integer(raw.to_s, 10)
          # I17 Part 8 (judge Finding 8): a negative budget is the 422's
          # teaching line, never a DB CHECK 500.
          if value.negative?
            errors << "#{name} must not be negative"
            return 0
          end
          # I01 DR-27: the upper-bound twin — a budget past the column's own
          # ceiling (read from the live catalog) is the teaching 422 too. The
          # 2026-12-03 19:02:54 incident: a token budget past the int4 wall
          # was `PG::NumericValueOutOfRange` at the INSERT, a 500.
          ceiling = Kquest::Ui::BudgetCap.ceiling(conn, name)
          if value > ceiling
            errors << Kquest::Ui::BudgetCap.refusal(name, ceiling)
            return 0
          end
          value
        rescue ArgumentError, TypeError
          errors << "#{name} must be an integer"
          0
        end

        def spend_budget(raw, errors)
          value = BigDecimal(raw.to_s)
          if value.negative?
            errors << "spend_budget_usd must not be negative"
            return BigDecimal("0")
          end
          value
        rescue ArgumentError, TypeError
          errors << "spend_budget_usd must be a decimal"
          BigDecimal("0")
        end

        # The quest's θ — the shape of attention (depth | balanced | breadth) —
        # validated against the LIVE `ck_quests_theta` catalog
        # (OperatorWrite.thetas, the phase_kinds twin); a blank is the column's
        # own default. The 422's teaching line names the admitted values and
        # what the field IS — never a DB CHECK 500.
        def theta_param(raw, errors)
          value = raw.to_s.strip
          return "balanced" if value.empty?

          admitted = Kquest::Ui::OperatorWrite.thetas(conn)
          return value if admitted.include?(value)

          errors << "theta must be one of #{admitted.join(', ')} — the shape of attention, how " \
                     "wide a round works (depth: one direction, worked all the way; balanced: the " \
                     "skeleton's owed set; breadth: fan out and grade); got \"#{value}\""
          "balanced"
        end

        # The quest's `stop` — what ends it when nothing is owed (scope-complete
        # | churn) — validated against the LIVE `ck_quests_stop` catalog; a
        # blank is the column's own default.
        def stop_param(raw, errors)
          value = raw.to_s.strip
          return "scope-complete" if value.empty?

          admitted = Kquest::Ui::OperatorWrite.stops(conn)
          return value if admitted.include?(value)

          errors << "stop must be one of #{admitted.join(', ')} — what ends the quest when nothing " \
                     "is owed (scope-complete: the owed set empties; churn: keep promoting from " \
                     "the map until it is empty); got \"#{value}\""
          "scope-complete"
        end

        # The routing map rides the form as a JSON object string; a missing
        # field is the empty map (the quests row's own default).
        def config_param(raw, name, errors)
          return {} if raw.nil? || raw.to_s.strip.empty?

          parsed = JSON.parse(raw.to_s)
          raise TypeError unless parsed.is_a?(Hash)

          parsed
        rescue JSON::ParserError, TypeError
          errors << "#{name} must be a JSON object"
          {}
        end
      end
    end
  end
end

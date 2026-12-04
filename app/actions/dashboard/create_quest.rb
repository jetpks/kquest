# frozen_string_literal: true

module Kquest
  module Actions
    module Dashboard
      # POST /quests — CREATE QUEST (I16 Part 3): the pre-briefing form
      # (topic + budgets + routing map + mode) into a `quests` row — state
      # `active`, provenance `fresh`, process_config/model_config from the
      # form's routing map, `mode` = the question the quest asks (quest
      # restructure stage 2, I21 `explore-survey`; I01 DR-26) — validated
      # against the LIVE `ck_quests_mode` catalog, never a Ruby list; a
      # blank mode is the column's own default, `report`. It creates the ROW
      # ONLY: no session, no worker, no briefing (the interactive briefing
      # is I17's console half; the launcher owns worker boot and finds the
      # quest on its own tick).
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
          mode = mode_param(req.params[:mode], errors)

          return halt_unprocessable(res, errors) unless errors.empty?

          quest_id = conn[:quests].insert(
            user_id: user.id, topic: topic, state: "active", provenance_kind: "fresh",
            web_call_budget: web_call_budget, token_budget: token_budget,
            spend_budget_usd: spend_budget_usd, mode: mode,
            model_config: Sequel.lit("?::jsonb", JSON.generate(model_config)),
            process_config: Sequel.lit("?::jsonb", JSON.generate(process_config))
          )
          redirect_with_flash(res, "/quests/#{quest_id}",
                              notice: "Quest created — next: run the interactive briefing to launch the worker.")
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

        # The quest's mode — the question it asks (report | depth | breadth |
        # library) — validated against the LIVE `ck_quests_mode` catalog
        # (OperatorWrite.quest_modes, the phase_kinds twin); a blank is the
        # column's own default. The 422's teaching line names the admitted
        # modes and what a mode is — never a DB CHECK 500.
        def mode_param(raw, errors)
          value = raw.to_s.strip
          return "report" if value.empty?

          admitted = Kquest::Ui::OperatorWrite.quest_modes(conn)
          return value if admitted.include?(value)

          errors << "mode must be one of #{admitted.join(', ')} — the question this quest asks " \
                     "(its work kind); got \"#{value}\""
          "report"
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

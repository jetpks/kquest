# frozen_string_literal: true

require "json"

module Quest
  module Actions
    # The steering doors' SHARED override-param law (I06 operator-repair-session,
    # Lane B's extraction latitude): the only-raise budget edits (I06 §6.2), the
    # shallow jsonb config merges (P-REREAD), the note-required-on-override
    # teaching, and the ledger-note composer — ONE copy, composed by the resume
    # door, the restart door, and the RepairSession end-and-resume door; never
    # duplicated. Behavior byte-preserved: every body is the landed resume
    # door's, verbatim; the frozen resume/restart tests stay green unamended.
    module ConsoleOverrideParams
      PHASE_KINDS = %w[decompose frontier-build descent descent-drain synthesis verification].freeze

      # Raised INSIDE the transaction before any write — the teaching 422.
      class Refusal < StandardError; end

      def validate(req)
        overrides_present = budget_present?(req, "web_call_budget") ||
                            budget_present?(req, "token_budget") ||
                            spend_present?(req) ||
                            parse_json_object(req, :process_config) ||
                            parse_json_object(req, :model_config)
        return "a note is required whenever an override is present — the ledger records who/why" \
          if overrides_present && req.params[:note].to_s.strip.empty?

        %w[web_call_budget token_budget].each do |name|
          next unless budget_present?(req, name)

          proposed = Integer(param(req, name).to_s, 10)
          # I01 DR-27: a raise past the column's own ceiling (read from the
          # live catalog) is the teaching 422 — here, BEFORE the transaction,
          # never `PG::NumericValueOutOfRange` out of the UPDATE.
          ceiling = Kquest::Ui::BudgetCap.ceiling(conn, name)
          return Kquest::Ui::BudgetCap.refusal(name, ceiling) if proposed > ceiling
        rescue ArgumentError, TypeError
          return "#{name} must be an integer"
        end
        if spend_present?(req)
          begin
            BigDecimal(param(req, :spend_budget_usd).to_s)
          rescue ArgumentError, TypeError
            return "spend_budget_usd must be a decimal"
          end
        end
        %i[process_config model_config].each do |name|
          next unless param(req, name) && !param(req, name).to_s.strip.empty?

          return "#{name} must be a JSON object" if parse_json_object(req, name).nil?
        end
        validate_model_config(parse_json_object(req, :model_config))
      end

      def validate_model_config(merge)
        return nil unless merge

        merge.each do |kind, model|
          unless PHASE_KINDS.include?(kind.to_s)
            return "model_config keys are phase kinds (#{PHASE_KINDS.join(', ')}) — got #{kind}"
          end
          return "model_config values are non-empty strings — got #{kind}=#{model.inspect}" \
            unless model.is_a?(String) && !model.strip.empty?
        end
        nil
      end

      # Hanami params are symbol-keyed; the symbol-else-string read keeps the
      # helpers honest for both spellings.
      def param(req, key)
        req.params[key.to_sym] || req.params[key.to_s]
      end

      def budget_present?(req, name)
        !param(req, name).nil? && !param(req, name).to_s.strip.empty?
      end

      def spend_present?(req)
        !param(req, :spend_budget_usd).nil? && !param(req, :spend_budget_usd).to_s.strip.empty?
      end

      # A JSON object string → Hash; present-but-invalid → nil (the caller
      # refuses — never a silent no-op, never a 500).
      def parse_json_object(req, name)
        raw = param(req, name)
        return nil if raw.nil? || raw.to_s.strip.empty?

        parsed = JSON.parse(raw.to_s)
        parsed.is_a?(Hash) ? parsed : nil
      rescue JSON::ParserError
        nil
      end

      # ── the recorded edits (INSIDE the ledgered transaction) ─────────────

      # The ONLY-RAISE budget edits (I06 §6.2): each present budget must be
      # strictly GREATER than the current column, else the teaching refusal —
      # no row, no state change, no config change.
      def apply_budget_raises!(quest, req, changes)
        raises = {}
        %w[web_call_budget token_budget].each do |param|
          next unless budget_present?(req, param)

          current = quest.fetch(param.to_sym)
          proposed = Integer(param(req, param).to_s, 10)
          unless proposed > current
            raise Refusal, "#{param} is #{current} — a cap may only RAISE on resume (I06 §6.2)"
          end
          raises[param.to_sym] = proposed
          changes << "#{param} #{current}→#{proposed}"
        end
        if spend_present?(req)
          current = quest.fetch(:spend_budget_usd)
          proposed = BigDecimal(param(req, :spend_budget_usd).to_s)
          unless proposed > current
            raise Refusal, "spend_budget_usd is #{current.to_s('F')} — " \
                           "a cap may only RAISE on resume (I06 §6.2)"
          end
          raises[:spend_budget_usd] = proposed
          changes << "spend_budget_usd #{current.to_s('F')}→#{proposed.to_s('F')}"
        end
        conn[:quests].where(id: quest.fetch(:id)).update(raises) unless raises.empty?
      end

      # The shallow jsonb merges (the runner re-reads the FULL live config at
      # every boundary — P-REREAD): process_config["modes"] is the
      # advisory→hard seam, process_config["overlays"] the quest-local law
      # carrier; model_config names the routing per phase kind. Every changed
      # top-level key lands in the ledger note as from→to.
      def apply_config_merges!(quest, req, changes)
        %i[process_config model_config].each do |param|
          merge = parse_json_object(req, param)
          next unless merge

          current = quest.fetch(param) || {}
          current = JSON.parse(current) if current.is_a?(String)
          merged = current.merge(merge) # SHALLOW — the frozen merge shape
          merged.keys.select { |k| merged[k] != current[k] }.each do |key|
            changes << "#{param}.#{key} #{current[key].inspect}→#{merged[key].inspect}"
          end
          conn[:quests].where(id: quest.fetch(:id))
                       .update(param => Sequel.lit("?::jsonb", JSON.generate(merged)))
        end
      end

      # The ONE ledger row's note: the door, every changed key from→to, and
      # who/why (the note param when an override was present). `door:` is the
      # door's own name token — the resume/restart doors pass theirs (the
      # frozen notes stay byte-identical), the end-and-resume door its own.
      def ledger_note(user, req, changes, door:)
        note = "ui console #{door} door — operator #{user.username}"
        note += " — #{changes.join('; ')}" unless changes.empty?
        why = param(req, :note).to_s.strip
        note += " — why: #{why}" unless why.empty?
        note
      end
    end
  end
end

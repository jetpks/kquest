# frozen_string_literal: true

require "digest"
require "gigatoken"
require "json"

require_relative "inference_busy"
require_relative "../ui/console_agent_log"

module Kquest
  module Engine
    # The turn cycle (I04 §2.2, R-039/R-040): context assembly hand-off (from
    # a PHASE CONTRACT object supplied by the CALLER — ENTRY 4/6 own real
    # contracts; half (a) callers are tests + the headless script),
    # `Chat#step` invocation, outcome classification (final+tools → next
    # turn; final empty no tools → FM-01 → the phase-attempt accounting;
    # raise → RetryGovernor via the failure-modes classes), terminal
    # conditions from the phase contract, and the turn-boundary checks
    # (budgets FM-17, pause flag FM-19, ceiling check FM-02). The turn
    # transaction: the TranscriptLedger append + the SpendRecorder rows land
    # together (I04 §9). The loop NEVER re-implements streaming, request
    # building, or tool dispatch (DR-13) — and never blocks the reactor
    # (fiber-native law).
    #
    # The phase contract duck type (caller-supplied):
    #   assemble_context(turn)  → {instructions: String, messages: [Message]}
    #   terminal?(turn:, chat:) → Boolean
    #   max_turns               → Integer
    #
    # `pause_at_ceiling:` — the hard wall's LAW for this session (I04 DR-14, I31
    # `turn-cap-and-wall`; operator ruling 2026-12-05: "4. should be
    # end-and-route"). The driver knows no phase kind (the engine layer never
    # reads the transition vocabulary): the CALLER states the law. `true` (the
    # default — every constructor that states nothing keeps today's behavior
    # byte-identically: the finishers' phase sessions, the operator's briefing
    # and repair exchanges, the ladder) is pause-and-present — the DR-06 menu
    # recorded on the phase row, the session ended at the ceiling, the quest
    # paused. `false` — PhaseRunner#drive_session passes it for a WORK phase —
    # is end-and-route: the session ends at the turn boundary with NO supervisor
    # call (no menu record, no pause); the runner banks the session, marks the
    # round COMPLETE with the wall as provenance, and the boundary routes.
    # The warn band is not this seam's (pressure, never a stop — unchanged).
    class LoopDriver
      attr_reader :chat, :turns

      def initialize(conn:, desk:, harness:, ledger:, budgeter:, watch:, governor:,
                     supervisor:, contract:, config:, tools: [], chat: nil,
                     publisher: nil, sleeper: ->(s) { sleep s }, tokenizer: nil,
                     pause_at_ceiling: true)
        @conn = conn
        @config = config
        @desk = desk
        @harness = harness
        @ledger = ledger
        @budgeter = budgeter
        @watch = watch
        @governor = governor
        @supervisor = supervisor
        @contract = contract
        @publisher = publisher
        @sleeper = sleeper
        @chat = chat || Fast::Completions::Chat.new(client: desk.client, model: desk.model)
        # The FM-02 measure (2026-11-28 token ruling): the provider's OWN
        # tokenizer via gigatoken (packaged encodings load offline; the
        # row declares which). Tests inject a fixed-count double for
        # precise band placement.
        @tokenizer = tokenizer || self.class.tokenizer_for(desk.tokenizer_encoding)
        @harness.register!(@chat, tools: tools) # the registration IS the restriction (I05 §8)
        @turns = 0
        @result_notes = []
        @empty_retries = 0
        # FM-27: the kept-tool-call teach counter (the leak cap's budget)
        @leak_teaches = 0
        @last_request_fingerprint = nil
        @last_served_seed = nil
        # FM-02 bookkeeping: the one-per-band ops signal + the one-per-session
        # warn note (warn is pressure, not a stop — it never ends anything)
        @ceiling_signal_band = nil
        @warn_noted = false
        @pause_at_ceiling = pause_at_ceiling
        # The pane's tool-result cursor: results ride agent.turn (the same
        # event as the blocks, in the blob's own order — final, then its
        # tool_result lines; ConsoleAgentLog renders the same shape). The
        # separate mid-turn agent.result publish INVERTED the order (results
        # landed above the thinking that produced them — publish order ≠
        # conversation order, the 2026-11-28 live catch).
        @published_tool_seq = 0
      end

      # The encoding load is ~0.4 s of gunzip + parse and NEVER varies within
      # a process (the driver is built per session, so the serial suite paid
      # the load on every construction — I28). One tokenizer per encoding
      # name, memoized at the class: the driver only ever ENCODES with it
      # (read-only), so a shared tokenizer is behaviorally the per-driver
      # load it replaces. The injected `tokenizer:` test seam is unchanged
      # and never touches the cache; a failed load raises every time (only
      # a loaded tokenizer is memoized).
      def self.tokenizer_for(encoding)
        @tokenizers ||= {}
        @tokenizers[encoding] ||= Gigatoken::Tokenizer.load(encoding)
      end

      # Observability notes (budget routes, ceiling exits, shrink records) —
      # the returned evidence; never a silent continue.
      attr_reader :result_notes

      def run
        loop do
          verdict = boundary_checks!
          return verdict if verdict != :continue

          # I06-RS A4: the turn-end three-zeros guard's seam — the consult
          # rides the terminal acceptance (the FM-27 teachable-moment shape).
          if @contract.terminal?(turn: @turns, chat: @chat) && terminal_remediation_gate
            return :terminal
          end
          return :turn_cap if @contract.respond_to?(:max_turns) && @turns >= @contract.max_turns

          outcome = run_turn(@turns)
          @turns += 1
          return outcome if %i[budget_paused paused ceiling_ended].include?(outcome)

          # The drain window (2026-11-28 overnight law): an empty completion
          # leaves the failed stream's generation possibly still draining at
          # the serving layer — the gem client's pooled connection AND the
          # gateway's per-model pool are one-stream-at-a-time (tart's shape;
          # the overnight churn re-fired retries into that pool until every
          # session died at the transport cap). WAIT before the retry turn
          # so the mid-flight generation finishes and releases the pool.
          if outcome == :empty_completion
            drain = Engine.config_value(@config, "engine.transport_drain_s")
            @sleeper.call(drain) if drain.positive?
          end

          # :tools_ran/:final/:empty_completion/:retrying/:context_shrunk/
          # :taught_tool_leak → the loop continues (fresh seed, next turn;
          # a taught leak re-issues with the corrective in the context).
        end
      ensure
        @desk.close
      end

      # One turn: context assembly hand-off → `Chat#step` → classification →
      # the turn transaction (ledger append + spend rows, I04 §9).
      def run_turn(turn)
        context = @contract.assemble_context(turn)
        apply_context!(context)

        final = @chat.step do |event|
          @ledger.observe(event)
          tap_live!(event)
        end
        clear_inference_busy!
        record_request_facts!
        outcome = classify(final)
        persist_turn(final: final, turn: turn, stop_reason: final.stop_reason)

        # FM-27 (the 2026-11-28 fiber-quest stop, root-caused 2026-11-29): a
        # hallucinated tool call (an UNOFFERED name — the live event was
        # `edges_placeholder`) is refused by the engine and emitted as
        # message TEXT; before the tensorfold dialect the signal died in the
        # gateway and the loop sailed on blind — the missing edge failed the
        # three-zeros sweep three phases later and stopped the quest. The
        # dialect's kept_tool_calls metadata now arrives on the final Message
        # (engine_metadata — response-side, captured only when the provider
        # row declares the tensorfold dialect): TEACH in-session — the
        # corrective rides the conversation as a user message, audited +
        # alerted like any refusal — and the turn continues, bounded by the
        # teach cap's escalation (never the sweep's after-the-fact stop).
        return :taught_tool_leak if teach_kept_tool_calls!(final)

        outcome == :empty_completion ? empty_completion!(turn) : outcome
      rescue Fast::Completions::CancelledError
        # FM-19: NO phantom terminal, the half-streamed turn never appended;
        # committed mutations (tool_calls rows) survive. The cancelled
        # completion's error row is still an event (E-SPEND).
        @ledger.drop_buffer!
        flush_spend!
        @supervisor.pause_quest!(user_id: @desk.session.fetch(:user_id),
                                 quest_id: @desk.session.fetch(:quest_id),
                                 note: "FM-19: pause delivered mid-turn — the in-flight turn " \
                                       "cancelled (no phantom terminal)")
        @supervisor.bank_session!(session_id: @desk.session.fetch(:id))
        :paused
      rescue Fast::Completions::Error => e
        # The failure-table path: persist the salvage/usage audit FIRST (the
        # salvage is the only recoverable mid-turn token count), then
        # classify + retry/escalate. The request facts (fingerprint/seed) are
        # recorded even on the failed step — the FM-03 guard compares the
        # attempt that JUST ran.
        record_request_facts!
        @conn.transaction do
          @ledger.flush_salvage!
          flush_spend!
        end
        handle_failure!(e)
      end

      # The outcome classification (I04 §2.2): final + tools ran → next turn;
      # final empty, no tools → FM-01 (retryable); (raises classify via the
      # governor).
      def classify(final)
        content = final.content
        return :tools_ran if content.any? { |block| block.is_a?(Hash) && block[:type] == :tool_call }

        empty_text_only = content.all? do |block|
          block.is_a?(Hash) && block[:type] == :text && block[:text].strip.empty?
        end
        return :empty_completion if content.empty? || empty_text_only

        :final
      end

      private

      # The FM-03 complement's inputs (the last request's fingerprint + seed)
      # — recorded after each step for the governor's identical-(body, seed)
      # refusal. The messages ARE the request body's variable content (the
      # sampling params are fixed); the seed is the decorator's.
      def record_request_facts!
        @last_request_fingerprint = Digest::SHA256.hexdigest(@chat.messages.map(&:to_h).to_s)
        @last_served_seed = @desk.client.last_served_seed
        nil
      end

      # E-NOECHO: the assembled context carries NO model/config identity
      # strings — identity lives in `sessions.model`/`usage_events.model`
      # only (I04 §5.5).
      #
      # Two scopes, deliberately different:
      # - the E-NOECHO scan reads the contract's ASSEMBLY (what the contract
      #   injects — the model's own utterances are not the contract's echo);
      # - the token measure reads the REAL request body. The contract's
      #   assembly is turn-independent (its message half is the initial user
      #   message), so the accrued conversation lives on `@chat.messages`.
      #   Reading only the assembly froze `context_tokens_peak` at the first
      #   turn's ~5k while the provider saw 19.5k (the 2026-12-06 bug: the
      #   console's context bar never moved).
      def apply_context!(context)
        identity_strings = [@desk.row[:model_id], @desk.row[:base_url], @desk.row[:name]]
        haystack = [context[:instructions].to_s,
                    *context[:messages].map { |m| m.to_h.to_s }].join("\n")
        leaked = identity_strings.compact.select { |s| !s.empty? && haystack.include?(s) }
        payload = context_payload(context)
        raise Error, "prompt-echo prohibition (E-NOECHO): the assembled context carries model/config " \
                     "identity string(s) #{leaked.inspect} — identity lives in sessions.model/" \
                     "usage_events.model only; fix the phase contract's assembly" if leaked.any?

        # FM-02's honest measure (the 2026-11-28 token ruling): tokenize
        # the ACTUAL payload the model is about to see with the provider's
        # own tokenizer. GB/s BPE makes the full-window count a per-turn
        # non-event. The bands compare this count to the provider's window;
        # the running peak lands on the sessions row (the tripwire view and
        # the SR-15/SR-16 guard read it — token-accurate, never an estimate).
        tokens = @tokenizer.encode(payload).size
        @budgeter.record_context_tokens!(tokens)
        @conn[:sessions].where(id: @desk.session.fetch(:id))
                        .update(context_tokens_peak: Sequel.lit(
                          "GREATEST(COALESCE(context_tokens_peak, 0), #{Integer(tokens)})"
                        ))
        nil
      end

      # The request as text for tokenization/echo-scan: the system
      # instructions plus the ACCRUED conversation (≈ the provider's
      # chat-template rendering within a few percent — deterministic and
      # slightly conservative, never a byte heuristic).
      def context_payload(context)
        [context[:instructions].to_s,
         *@chat.messages.map { |m| JSON.generate(m.to_h) }].join("\n")
      end

      def persist_turn(final:, turn:, stop_reason:)
        @conn.transaction do
          @ledger.append_turn(final: final, turn: turn, stop_reason: stop_reason)
          @budgeter.record_transcript_bytes!(@ledger.bytes)
          flush_spend!
        end
        @watch&.observe_transcript!(@ledger.bytes)
        # FM-02's ops signal, once per band escalation (warn → hard), from
        # the REAL token count — never per turn, never from bytes.
        band = @budgeter.ceiling_band
        if band != :ok && @ceiling_signal_band != band
          @ceiling_signal_band = band
          @watch&.observe_context_ceiling!(@budgeter.context_tokens,
                                           window_tokens: @desk.ceiling_hard_tokens)
        end
        publish_agent_turn!(final: final)
        nil
      end

      # ── the streaming pane's events (the 2026-11-28 SSE ask: the pane
      # rides the quest stream). agent.live is a PER-DELTA PASS-THROUGH
      # (2026-12-01, the operator's ruling: "streaming straight through to
      # the frontend exactly when and where we get it from the engine" —
      # the old ~1/s throttle coalesced tokens into a jarring chunk per
      # second): every gem event publishes its INCREMENT at once, as a
      # structured op — a thinking delta, a text delta, a tool call's start
      # (its name) and its argument deltas — so the pane streams thinking
      # AS THINKING (an open reasoning row) and a call AS A CALL (running,
      # arguments growing), and the reader follows token by token. The pane
      # ACCUMULATES the ops (AGENTS.md: increments accumulate; the
      # persisted turn and the windowed read are the truth layer). The
      # transport is pass-through end to end (XADD per event → XREAD BLOCK 0
      # fanout → per-entry SSE write), so nothing else buffers. agent.turn
      # carries the persisted turn's blocks AND its tool results, in the
      # conversation's own order, and clears the pane's live state.
      def tap_live!(event)
        op = live_op(event)
        return nil unless op
        @publisher&.publish_quest(@desk.session.fetch(:quest_id), "agent.live",
                                  {"quest_id" => @desk.session.fetch(:quest_id).to_s,
                                   "session_id" => @desk.session.fetch(:id).to_s,
                                   "phase_id" => @desk.session.fetch(:phase_id).to_s,
                                   "kind" => "live",
                                   "delta" => [op]})
        nil
      end

      # One gem event → one live op (the pane's LiveOp shape), or nil for
      # events the pane does not render. `append: true` extends the last
      # block of that type; otherwise the pane opens a new block.
      def live_op(event)
        case event.type
        when :thinking_delta
          {type: "thinking", text: event.delta.to_s}
        when :text_delta
          {type: "text", text: event.delta.to_s}
        when :tool_call_start
          block = Array(event.partial&.content)[event.content_index.to_i] || {}
          {type: "tool_call", tool: block[:name].to_s, arguments: ""}
        when :tool_call_delta
          {type: "tool_call", tool: "", arguments: event.delta.to_s, append: true}
        end
      end

      def publish_agent_turn!(final:)
        return unless @publisher

        session = @desk.session
        phase = @conn[:phases].where(id: session.fetch(:phase_id)).first
        # append_turn's own coercion: the gem's live Message → to_h (symbol keys)
        content = final.respond_to?(:to_h) ? final.to_h[:content] : nil
        # The pane's own mapping (ConsoleAgentLog.final_lines), symbol-keyed
        # (the gem's live Message, not the blob's JSON): thinking, text
        # (empty skipped), tool_call (name + capped arguments).
        lines = Array(content).filter_map do |block|
          case block[:type]
          when :thinking then {kind: "thinking", body: block[:thinking].to_s[0, Kquest::Ui::ConsoleAgentLog::THINKING_CLAMP]}
          when :text
            text = block[:text].to_s.strip
            {kind: "assistant", body: text} unless text.empty?
          when :tool_call
            args = block[:arguments].is_a?(Hash) ? JSON.generate(block[:arguments]) : block[:arguments].to_s
            {kind: "tool_call", tool: block[:name].to_s, excerpt: args[0, Kquest::Ui::ConsoleAgentLog::ARGS_CLAMP]}
          end
        end
        # The turn's tool results ride the SAME event, after the blocks —
        # the ledger blob's own order (final, then its tool_result lines),
        # the same shape the windowed read serves. This is the canonical
        # order fix: the old separate agent.result event published MID-TURN
        # (as each tool completed) while the blocks published at persist —
        # so a result always landed ABOVE the thinking and the call that
        # produced it (observed live in the fiber quest's transcript).
        result_rows = @conn[:tool_calls]
                      .where(session_id: session.fetch(:id))
                      .where(Sequel[:seq] > @published_tool_seq)
                      .order(:seq).to_a
        result_rows.each do |row|
          # Duck-typed, never class-checked: Sequel's JSONBHash responds to
          # fetch/key? without being a Hash subclass (5.110), a raw String is
          # parsed, anything else degrades to the empty shape.
          raw = row[:result]
          rendered = if raw.respond_to?(:key?)
                        raw
                      elsif raw.is_a?(String)
                        (JSON.parse(raw) rescue {})
                      else
                        {}
                      end
          lines << {kind: "tool_result", tool: row[:tool].to_s,
                    excerpt: rendered["content"].to_s[0, Kquest::Ui::ConsoleAgentLog::RESULT_CLAMP],
                    is_error: row[:ok] == false || rendered["is_error"] == true}
        end
        @published_tool_seq = result_rows.last[:seq] if result_rows.any?
        @publisher.publish_quest(session.fetch(:quest_id), "agent.turn",
                                 {"quest_id" => session.fetch(:quest_id).to_s,
                                  "session_id" => session.fetch(:id).to_s,
                                  "phase_id" => session.fetch(:phase_id).to_s,
                                  "phase_kind" => phase && phase.fetch(:kind),
                                  "phase_round" => phase && phase.fetch(:round_no),
                                  "phase_attempt" => phase && phase.fetch(:attempt_no),
                                  "lines" => lines})
        nil
      end

      def flush_spend! = @desk.spend.flush!

      # FM-27 — the kept-tool-call teachable moment: the engine's
      # runtime-metadata object (fast-completions 0.12.0, dialect
      # engine_metadata_field) names the tool-call envelopes the engine KEPT
      # as assistant text because they named an unoffered tool or were
      # malformed. The model believes it called a tool; nothing executed.
      # TEACH: a corrective user message naming the leaked tool(s) and the
      # session's legal surface (the harness's refusal vocabulary — the
      # model already knows the shape), an audit row (E-AUDIT parity — the
      # structured unknown-tool path audits every refusal), a transcript
      # `teaching` line (the operator reads what the model was taught, in
      # stream order), and an assurance alert. Bounded by
      # engine.tool_leak_teach_cap; past the cap the leak escalates through
      # the SAME phase-attempt machinery as FM-01 (a phase attempt is never
      # burned below the cap; the cap's exhaustion is loud, never silent).
      # A dialect that captures nothing (or an engine that writes no
      # metadata) sees `nil` and the seam is inert — no heuristic ever flags
      # content on its own.
      def teach_kept_tool_calls!(final)
        meta = final.respond_to?(:engine_metadata) ? final.engine_metadata : nil
        kept = meta.is_a?(Hash) ? meta["kept_tool_calls"] : nil
        return false unless kept.is_a?(Hash)

        total = kept.fetch("unoffered", 0).to_i + kept.fetch("malformed", 0).to_i
        return false unless total.positive?

        names = Array(kept["unoffered_names"]).map(&:to_s).reject(&:empty?)
        names = ["(malformed markup)"] if names.empty?
        teaching = kept_tool_call_teaching(names)

        @chat.add_message(Fast::Completions::Message.user(teaching))
        audit_tool = names.join(", ")[0, 120]
        @conn.transaction do
          @ledger.record_tool_call!(tool: audit_tool, args: {},
                                    result: {content: teaching, is_error: true},
                                    ok: false, error_class: "UnofferedToolCall")
        end
        @ledger.append_teaching!(body: teaching)

        @leak_teaches += 1
        cap = Engine.config_value(@config, "engine.tool_leak_teach_cap")
        if @leak_teaches <= cap
          publish_alert!("the model emitted tool-call markup for unoffered tool(s) " \
                         "#{names.join(', ')} — the engine kept it as text and NOTHING executed; " \
                         "taught the legal surface (#{@leak_teaches}/#{cap}), the turn continues", \
                         predicate: "unoffered_tool_call", signal: "kept_tool_calls")
          return true
        end

        @leak_teaches = 0 # the escalated attempt gets its own teach budget
        escalate_phase_attempt!("unoffered-tool-call leaks exhausted the teach cap (#{cap})",
                                "FM-27: unoffered-tool-call leak")
        true
      end

      # The corrective's text (the harness's unknown-tool refusal vocabulary,
      # adapted to the leak's reality: the call never was a call — it rode as
      # text, so the model must re-issue, not merely rename).
      KEPT_TOOL_CALL_TEACHING = "TEACHING: your tool-call markup for <names> was emitted as " \
                                "message TEXT — the engine did NOT execute it: no call happened, " \
                                "nothing was mutated. This session's legal tools: <legal-tools>; " \
                                "re-issue the intended operation as a call to one of those " \
                                "(the tool name IS the operation; there is no op key)"

      def kept_tool_call_teaching(names)
        KEPT_TOOL_CALL_TEACHING.gsub("<names>", names.join(", "))
                               .gsub("<legal-tools>", @harness.legal_names.join(", "))
      end

      # ── the turn-end three-zeros guard (I06-RS A4) ──────────────────

      # The respond_to?-guarded seam: when the contract implements
      # `terminal_remediation`, its return is consulted BEFORE the terminal
      # is accepted. A String remediation rides the conversation as a USER
      # message (the FM-27 line), lands a durable transcript `teaching` line
      # (the operator reads what the model was taught, in stream order),
      # publishes an assurance_alert (predicate `graph_invalid_terminal`),
      # and the loop CONTINUES — the terminal is NOT accepted. nil (or a
      # contract without the hook — BriefingContract has none by
      # construction) accepts the terminal exactly as today. NOTHING else in
      # the turn cycle moves.
      def terminal_remediation_gate
        return true unless @contract.respond_to?(:terminal_remediation)

        remediation = @contract.terminal_remediation
        return true unless remediation

        @chat.add_message(Fast::Completions::Message.user(remediation))
        @ledger.append_teaching!(body: remediation)
        publish_alert!(remediation, predicate: "graph_invalid_terminal",
                                    signal: "terminal_remediation")
        false
      end

      # The FM-01/FM-27 shared escalation: a bounded in-session retry budget
      # exhausted — bump the phase attempt, alert the console, and at the
      # phase attempt cap bank the session + end LOUDLY (never silent). The
      # loop continues either way: the next turn is the fresh attempt's own
      # first turn.
      def escalate_phase_attempt!(detail, raise_prefix)
        cap = Engine.config_value(@config, "engine.phase_attempt_cap")
        phase = @conn[:phases].where(id: @desk.session.fetch(:phase_id)).first
        attempts = phase[:attempt_no].to_i + 1
        @conn[:phases].where(id: phase[:id]).update(attempt_no: attempts)
        publish_alert!("#{detail} — escalating to a phase attempt (#{attempts}/#{cap})")
        return unless attempts >= cap

        @governor.bank_session!(session_id: @desk.session.fetch(:id), phase_id: phase[:id],
                                reason: "#{raise_prefix} at the phase attempt cap (#{cap})")
        raise Error, "#{raise_prefix} exhausted the phase attempt cap (#{cap}) — " \
                     "session banked, phase attempt ended loudly (never silent)"
      end

      # FM-01, reclassified (the 2026-11-28 shakedown: TensorFold's empty
      # generations at deep context were burning PHASE attempts — three
      # empties crossed SR-08 and paused the quest, for a serving-layer
      # hiccup): an empty completion is now a TRANSPORT-CLASS failure — it
      # retries the turn with a FRESH seed (the decorator's per-request
      # injection makes this structural) inside the same session, bounded
      # by engine.transport_retry_cap, publishing an assurance alert so
      # the console names it, and never touching phases.attempt_no below
      # the transport cap. Only when the transport budget exhausts does it
      # escalate to the phase-attempt machinery (the original FM-01 law:
      # at phase_attempt_cap, bank the session + end loudly — never
      # silent).
      def empty_completion!(_turn)
        transport_cap = Engine.config_value(@config, "engine.transport_retry_cap")
        @empty_retries += 1
        if @empty_retries <= transport_cap
          publish_alert!("empty generation from the provider " \
                         "(#{@empty_retries}/#{transport_cap}) — retrying in-session with a " \
                         "fresh seed; a phase attempt is never burned below the transport cap")
          return :empty_completion
        end

        @empty_retries = 0 # the escalated attempt gets its own transport budget
        escalate_phase_attempt!("empty generations exhausted the transport retry cap " \
                                 "(#{transport_cap})", \
                                 "FM-01: empty completion")
        :empty_completion
      end

      # The empty-generation + kept-tool-call alerts (the watcher's shape):
      # assurance_alert on the quest stream, session/user/quest/phase-scoped.
      def publish_alert!(detail, predicate: "provider_empty_generation",
                                       signal: "empty_completion")
        return unless @publisher

        session = @desk.session
        @publisher.publish_quest(session.fetch(:quest_id), "assurance_alert",
                                 {"quest_id" => session.fetch(:quest_id).to_s,
                                  "user_id" => session.fetch(:user_id).to_s,
                                  "session_id" => session.fetch(:id).to_s,
                                  "phase_id" => session.fetch(:phase_id).to_s,
                                  "predicate" => predicate,
                                  "signal" => signal,
                                  "detail" => detail})
        nil
      end

      # The turn-boundary checks: budgets (FM-17), pause flag (FM-19),
      # ceilings (FM-02). Returns :continue when the loop may proceed.
      def boundary_checks!
        @budgeter.quest_token_budget ||= @conn[:quests]
                                           .where(id: @desk.session.fetch(:quest_id))
                                           .get(:token_budget)
        if @budgeter.budget_exhausted?
          @result_notes << {route: "never-reportless-finisher",
                            note: "FM-17: the token budget rollup reached the quest cap — no new " \
                                  "turns start; the never-reportless finisher discipline is " \
                                  "ENTRY 6's (a budget stop is never silently reportless)"}
          @supervisor.pause_quest!(user_id: @desk.session.fetch(:user_id),
                                   quest_id: @desk.session.fetch(:quest_id),
                                   note: "FM-17: budget ceiling at the turn boundary")
          return :budget_paused
        end

        if @supervisor.pause_requested?(@desk.session.fetch(:quest_id))
          @supervisor.pause_quest!(user_id: @desk.session.fetch(:user_id),
                                   quest_id: @desk.session.fetch(:quest_id),
                                   note: "FM-19: pause delivered at the turn boundary " \
                                         "(in-flight turn banked)")
          @supervisor.bank_session!(session_id: @desk.session.fetch(:id))
          return :paused
        end

        case @budgeter.ceiling_band
        when :warn
          # THE 2026-11-28 RULING: WARN IS NOT A STOP. The old warn arm
          # banked + paused exactly like the hard arm — two stops, one
          # wall. Warn is GRADUATED PRESSURE: ingestion is already refused
          # mid-flight (the budget-guard seam), and at the boundary the
          # session CONTINUES — the model wraps up with what it has and
          # the phase completes on its own bounded goal. Only the hard
          # band ends the session and pauses the quest (the churn fix's
          # pause lives there). One advisory note, once per session.
          unless @warn_noted
            @warn_noted = true
            pct = (100.0 * @budgeter.context_tokens / @desk.ceiling_hard_tokens).round
            @result_notes << {ceiling: "warn",
                              note: "FM-02 warn band: context window #{pct}% full " \
                                    "(#{@budgeter.context_tokens} of " \
                                    "#{@desk.ceiling_hard_tokens} usable tokens) — new ingestion " \
                                    "is refused; wrap up (the session continues; the hard wall " \
                                    "at 100% pauses for the operator)"}
          end
        when :hard
          # THE WALL (I04 DR-14, I31 — end-and-route on a work phase):
          # the session ends at the turn boundary, and the CALLER's law
          # decides what the end means. `pause_at_ceiling: false` (a WORK
          # phase): no supervisor call at all — the runner banks the session,
          # marks the round complete with the wall as provenance and the
          # boundary routes (the transition table decides: loop, hand-off, or
          # graph_invalid → remediate); the quest is NOT paused. Raising the
          # cap to 128 without this arm would have traded the cap stop for a
          # wall pause — the operator's ruling: "the bounding shouldn't be
          # turns, it should be the context window".
          # `pause_at_ceiling: true` — pause-and-present FOR REAL (the
          # 2026-11-28 churn fix, byte-identical): the finishers, and every
          # session whose caller states nothing (the briefing/repair
          # exchanges). The hard arm ends the session with the DR-06 menu AND
          # pauses the quest. Before the fix the ceiling arms returned
          # :ceiling_ended without pausing — the runner wrote a
          # pause-and-present note on an ACTIVE quest, the failed phase
          # re-ran, and every fresh session burned another window-full:
          # the infinite session-churn loop (observed live: sessions dying
          # every 4-9 minutes for two hours).
          tokens = @budgeter.context_tokens
          window = @desk.ceiling_hard_tokens
          percent = (100.0 * tokens / window).round
          menu = @budgeter.ceiling_menu_record
          if @pause_at_ceiling
            @supervisor.end_at_ceiling!(session_id: @desk.session.fetch(:id),
                                        phase_id: @desk.session.fetch(:phase_id), menu_record: menu)
            @supervisor.pause_quest!(user_id: @desk.session.fetch(:user_id),
                                     quest_id: @desk.session.fetch(:quest_id),
                                     note: "FM-02: context window exhausted (#{tokens} of " \
                                           "#{window} usable tokens, #{percent}%) at the turn " \
                                           "boundary — pause-and-present; the swap/compact routing " \
                                           "rides the resume door's model_config merge")
          end
          # The wall's evidence — the returned record (the runner writes it
          # to the work phase's result as provenance): the measured tokens,
          # the usable window, the percent, and the ceiling menu record.
          @result_notes << {ceiling: "hard", context_tokens: tokens, window_tokens: window,
                            percent: percent, menu: menu}
          return :ceiling_ended
        end

        :continue
      end

      # The failure path: the governor classifies (the failure table) and
      # executes — bounded jittered retry (the driver re-runs the turn; the
      # decorator injects the fresh seed), then bank + end the phase attempt
      # loudly (L2), pause for the operator-visible classes (L3).
      def handle_failure!(error)
        class_name = @governor.class_for(error)
        # A failure that is NOT the capacity signal ends any open inference-
        # busy window (I11): the previous burst is over — the registry entry
        # and the standby marker would otherwise outlive it (a stale
        # `waiting for inference` marker on a session failing for another
        # reason is a lie; a leaked registry entry would suspend the
        # session's subagent deadlines forever). The busy arm itself is
        # excluded — its own burst is just beginning.
        clear_inference_busy! unless class_name == :inference_busy
        case class_name
        when :context_length
          # FM-09: shrink + re-issue ONCE (fresh seed), then bank at the
          # boundary (the FM-02 ceiling machinery is the backstop).
          verdict = @budgeter.handle_context_error!
          if verdict == :reissue_once
            @budgeter.record_shrunk!
            @result_notes << {fm: "FM-09", action: "shrink-once",
                              note: "context length exceeded — the context is compacted and the " \
                                    "turn re-issues ONCE (never the same body); a second overflow banks"}
            return :context_shrunk
          end
          @governor.bank_session!(session_id: @desk.session.fetch(:id),
                                  phase_id: @desk.session.fetch(:phase_id),
                                  reason: "FM-09: unshrinkable context overflow — banked at the boundary")
          raise Error, "FM-09: context overflow could not be shrunk — session banked at the boundary"
        when :terminal
          # FM-10/FM-26: terminal classes fail loud, NO retry; a wire-level
          # dialect rejection (FM-10) or a final 401/403/404 (FM-26) pauses
          # the quest for reconfiguration via the provider seam.
          @governor.pause_quest!(user_id: @desk.session.fetch(:user_id),
                                 quest_id: @desk.session.fetch(:quest_id),
                                 note: "terminal failure: #{error.class}: #{error.message.to_s[0, 200]}")
          raise Error, "terminal failure (no retry): #{error.class}: #{error.message}"
        when :inference_busy
          # I11 — waiting, not failure: the gateway's `at_capacity` 429 means
          # another quest holds the inference thread. The busy arm never
          # raises at a cap (E2), so no bank/rescue wraps this branch — a
          # raise here would be the FM-03 replay guard firing, a genuine
          # defect that must surface loudly, not be absorbed. The Hash return
          # carries `burst_entry` — the alert publishes ONLY on the burst's
          # first backoff (the NULL→set marker transition), never per retry
          # (Grounds ruling 2: ten parked quests produce ten alerts, not a
          # stream). `phases.attempt_no` is never consulted (the FM-01
          # transport-class precedent carried to its own conclusion).
          burst = @governor.retry!(class_name, session: @desk.session,
                                   fingerprint: @last_request_fingerprint.to_s,
                                   seed: @last_served_seed)
          if burst.fetch(:burst_entry)
            cap = Engine.config_value(@config, "engine.inference_busy_backoff_cap_s")
            publish_alert!("inference capacity is at_capacity — the quest WAITS its turn with " \
                           "jittered backoff flattened at #{cap}s (waiting, not failing: " \
                           "never banked, never paused, never a phase attempt burned)", \
                           predicate: "awaiting-inference", signal: "inference_busy")
          end
          :retrying
        else
          begin
            @governor.retry!(class_name, session: @desk.session,
                             fingerprint: @last_request_fingerprint.to_s,
                             seed: @last_served_seed)
            :retrying
          rescue Kquest::Engine::Error
            # The class cap is exhausted: bank the session (committed
            # mutations survive) and end the phase attempt loudly.
            @governor.bank_session!(session_id: @desk.session.fetch(:id),
                                    phase_id: @desk.session.fetch(:phase_id),
                                    reason: "#{class_name} retry cap exhausted (L2)")
            raise
          end
        end
      end

      # The success seam (I11 F3, frozen name): the quest is progressing
      # again — the standby marker dies, the InferenceBusy registry entry
      # dies, and the busy burst's bookkeeping resets so the NEXT burst
      # re-enters at attempt 1 (re-marks, re-alerts). Gated on the registry
      # (an in-memory Set lookup): a quest that was never busy pays nothing,
      # and the clear happens exactly once per burst, never a per-turn
      # marker write. Runs after EVERY successful `@chat.step` and — the
      # same seam, the same honesty — whenever a failure that is NOT the
      # capacity signal ends the busy window (see handle_failure!).
      def clear_inference_busy!
        session = @desk.session
        return unless InferenceBusy.busy?(session.fetch(:id))

        @governor.clear_busy!(session.fetch(:id))
        @supervisor.clear_awaiting_inference!(quest_id: session.fetch(:quest_id))
        nil
      end
    end
  end
end

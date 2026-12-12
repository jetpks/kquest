# frozen_string_literal: true

require "json"

module Kquest
  module Engine
    # The dispatch contract (I04 §2.4, R-039/R-044): registers the session's
    # legal tool classes into `Chat#with_tools` (for subagent sessions the
    # profile's restricted list — the registration IS the restriction,
    # I05 §8) and wraps every `execute` with:
    #   (a) the same-transaction audit write (`tool_calls` row in the SAME
    #       transaction as the mutation — the transaction shape is THIS
    #       harness-owned Sequel transaction the tool's writes join);
    #   (b) the per-call deadline watchdog (FM-04: TERM → grace → liveness →
    #       KILL wherever subprocesses exist — day one the deadline cancels
    #       the tool's task and returns the LOUD teaching refusal);
    #   (c) result-size caps (truncation WITH a teaching note — the per-tool
    #       cap values are I05 R-052/I14's; the mechanism lands here);
    #   (d) budget guards (the seam; web-call counting is I14's tools);
    #   (e) the write-guard recheck before every mutation batch (FM-16
    #       defense-in-depth — the supervisor supplies the gate recheck; the
    #       recheck is a lock-free detection scan, exclusion lives in the
    #       quests-row gates).
    # Unknown tool names are intercepted BEFORE the gem's look-up (the
    # before-tool hook fires for every call): the call is routed to an
    # in-harness sink that returns the frozen teaching refusal (the frozen
    # `harness.md` `unknown-tool` text, byte-matched by the tests) and is
    # audited like any refusal; 3 consecutive unknown-tool calls escalate a
    # wedge-guard alert (`engine.unknown_tool_alert_at`, FM-12).
    class ToolHarness
      # The three frozen dispatch-contract texts (I05
      # artifacts/fixtures/harness.md). The TESTS parse the frozen fixture at
      # runtime and byte-compare these — the fixture is the law of record,
      # these constants are the implementation; drift is a test failure.
      UNKNOWN_TOOL_TEXT = "REFUSAL: no such tool: <name> — this session's legal tools: <legal-tools>; " \
                          "call one of those (the tool name IS the operation; there is no op key)"
      WRITE_GUARD_TEXT = "REFUSAL: WRITE-GUARD: quest <quest-id> is held by live writer session " \
                         "<session-id> (driver <driver>) — pause-and-resume to take over; this session " \
                         "may not mutate (one active writer per quest)"
      TOOL_DEADLINE_TEXT = "REFUSAL: TOOL-DEADLINE: <tool> exceeded tool_timeout_s (elapsed 120s; ran: " \
                           "source_grep pattern=… src=C13) — narrow the request (smaller range, " \
                           "narrower pattern, fewer rows) and retry; the session is alive and routes " \
                           "around it"

      # The fourth frozen harness text (I15 never-raw, BACKLOG H0): the
      # never-raw backstop's template — byte-identical to the new `harness.md`
      # `### refusal: tool-failure` line (the rig byte-compares the constant
      # against the runtime-parsed fixture). The model sees ONLY this line
      # for any non-domain exception inside a tool; the raw class stays in
      # the audit row (the census key stays truthful) and the raw message
      # with its backtrace reaches the operator log exactly once.
      TOOL_FAILURE_TEXT = "REFUSAL: TOOL-FAILURE: %{tool} failed inside the tool (%{class}) — an " \
                          "internal failure, not your arguments: retry the call once, then %{route}"

      # The per-tool route-around table (I15 A2): every frozen tool name
      # except `harness` itself maps to ITS concrete next step. Any unlisted
      # name (rig tools, a future tool) takes the default route.
      TOOL_FAILURE_ROUTES = {
        "claim_add" => "write the claim with a simpler text or move on and revisit it in a later turn",
        "evidence_add" => "re-read the passage (source_read or source_grep) and cite the served byte range again",
        "claim_set" => "read the claim with node_get and set the fields in a later call",
        "edge_add" => "check both ends with node_get and re-wire in a later call",
        "frontier_add" => "check the claim with node_get and re-submit",
        "frontier_close" => "check the claim with node_get and re-submit",
        "node_get" => "resolve the alias with list or search first",
        "neighbors" => "walk the node with paths or read it with node_get",
        "paths" => "walk the neighborhood with neighbors instead",
        "search" => "fall back to list (the same listing, cursor-paged)",
        "list" => "fall back to search (the same listing, text-filtered)",
        "source_list" => "address the source by its urn (kb:src:…) or re-read it later",
        "source_read" => "locate the passage with source_grep or retrieve, then read its chunk window",
        "source_grep" => "read the chunk windows with source_read or locate the passage with retrieve",
        "retrieve" => "locate the passage with source_grep over the staged corpus",
        "web_search" => "retry with a narrower query or fetch a known URL with web_fetch",
        "web_fetch" => "try another URL form (the raw or blob page) or web_search for the same target",
        "report_draft" => "re-open the draft with report_draft (the accumulated sections are durable) and continue",
        "report_bind" => "re-open the draft with report_draft, then bind again before ending",
        "status" => "continue the turn — the next status call re-reports the gate",
        "quest_status" => "continue the turn — the next quest_status call re-orients",
        "mass" => "read the gate numbers from quest_status",
        "subagent_spawn" => "do the band inline in this session or spawn again with a narrower band",
        "subagent_status" => "poll again with subagent_status — a lost child is reported there"
      }.freeze
      TOOL_FAILURE_DEFAULT_ROUTE = "route around it with a neighbouring tool and keep going — never guess the missing data"

      # The operator log seam (I15 A5): the default sinks ONE Console line —
      # subject-then-message, the serve-door precedent's shape; the subject
      # literal "tool-failure" is the operator's grep key. The constructor
      # keyword `failure_log:` replaces it in rigs (the recorder seam).
      DEFAULT_FAILURE_LOG = ->(line) { Console.logger.error("tool-failure", line) }

      # The unknown-tool interception sink's dispatch name (the before-hook
      # rewrites the call's name to this; the arguments gain the original
      # name under a reserved key — the assistant history block itself is
      # never mutated).
      class UnknownToolRefusal
        NAME = "kquest_unknown_tool_refusal"
        KEY = :__unknown_tool

        def initialize(harness) = @harness = harness

        def name = NAME
        def description = "No registered tool matches a call routed here; returns the session's " \
                          "teaching refusal naming the legal tools."
        def parameters = {"type" => "object", "properties" => {}}

        def execute(**args)
          original = args.delete(KEY).to_s
          {error: @harness.unknown_tool_refusal(original)}
        end
      end

      # The per-tool wrapper the gem sees: declaration readers forward; the
      # execute goes through the harness (deadline + audit + caps + guards).
      class HarnessedTool
        def initialize(tool, harness)
          @tool = tool
          @harness = harness
        end

        def name = @tool.name
        def description = @tool.description
        def parameters = @tool.parameters

        def constrained_sampling
          @tool.respond_to?(:constrained_sampling) ? @tool.constrained_sampling : nil
        end

        def mutates?
          @tool.respond_to?(:mutates?) ? !!@tool.mutates? : false
        end

        def execute(**args)
          # An intercepted unknown call audits under the name the MODEL called.
          audit_name = args.key?(UnknownToolRefusal::KEY) ? args[UnknownToolRefusal::KEY].to_s : name
          @harness.invoke(@tool, audit_name: audit_name, **args)
        end

        def respond_to_missing?(name, include_private = false)
          @tool.respond_to?(name, include_private) || super
        end

        def method_missing(name, *args, **kwargs, &block)
          if @tool.respond_to?(name)
            @tool.public_send(name, *args, **kwargs, &block)
          else
            super
          end
        end
      end

      # The mechanism's result cap (bytes of rendered content) — per-tool cap
      # VALUES are I05 R-052/I14's; this default serves until then.
      DEFAULT_RESULT_CAP_BYTES = 50_000
      CAP_NOTE = "\n[RESULT CAP: the result exceeded the cap and was TRUNCATED with this teaching " \
                 "note — never a silent truncation; narrow the request (fewer rows, smaller range, " \
                 "tighter pattern) and retry]"

      attr_reader :legal_names

      def initialize(conn:, session:, ledger:, config:, write_guard: nil, budgeter: nil,
                     watch: nil, result_cap: DEFAULT_RESULT_CAP_BYTES, deadline_sleeper: nil,
                     failure_log: nil, on_result: nil, on_start: nil)
        @conn = conn
        @session = session
        @ledger = ledger
        @config = config
        @write_guard = write_guard # the supervisor's gate recheck (raises on a live holder)
        @budgeter = budgeter
        @watch = watch
        # The 2026-11-28 streaming seam: the driver's SSE publisher tap —
        # every tool result (this method) fires it with the pane-rendered
        # shape. Optional; the ladder's rigs construct without it.
        @on_result = on_result
        # The INVOCATION seam (2026-12-06): fires at DISPATCH, before the tool
        # runs, with the session's cumulative invocation count — the console's
        # `tool.start` stream event. The audit row lands on completion, so the
        # completion-derived count sat still for the length of a slow call
        # (a first-touch source_read constructs the source's chunks) and the
        # operator read "completed" as "successful". Counting at dispatch
        # counts every call, refusals and failures included.
        @on_start = on_start
        @invocations = 0
        @result_cap = result_cap
        @tool_timeout = Engine.config_value(config, "engine.tool_timeout_s")
        @alert_at = Engine.config_value(config, "engine.unknown_tool_alert_at")
        @deadline_sleeper = deadline_sleeper # test injection over Kernel#sleep
        @failure_log = failure_log # the operator-log recorder seam (I15 A5); nil → Console
        @names = {}
        @unknown_streak = 0
        @alerts = []
      end

      attr_reader :alerts

      # Registers the session's legal surface (restricted for subagents — the
      # registration IS the restriction) plus the unknown-tool interception.
      def register!(chat, tools:)
        # Tool classes or instances (the gem's with_tools convention) — a
        # class instantiates (its default ctor takes no args); a class object
        # would collide with Ruby's Module#name in dispatch.
        instances = tools.map { |tool| tool.is_a?(Class) ? tool.new : tool }
        harnessed = instances.map { |tool| HarnessedTool.new(tool, self) }
        harnessed << HarnessedTool.new(UnknownToolRefusal.new(self), self)
        @names = harnessed.to_h { |tool| [tool.name, tool] }
        @legal_names = instances.map(&:name).freeze
        chat.with_tools(*harnessed)
        chat.before_tool_call { |tool_call| intercept_unknown!(tool_call) }
        chat
      end

      # The frozen `unknown-tool` teaching refusal (FM-12).
      def unknown_tool_refusal(name)
        UNKNOWN_TOOL_TEXT.gsub("<name>", name.to_s)
                         .gsub("<legal-tools>", @legal_names.join(", "))
      end

      # The frozen `tool-deadline` teaching refusal (FM-04): the elapsed and
      # ran segments are the template's substitution points.
      def tool_deadline_refusal(tool_name, elapsed_s, ran)
        TOOL_DEADLINE_TEXT.gsub("<tool>", tool_name.to_s)
                          .sub(/elapsed \d+s/, "elapsed #{elapsed_s}s")
                          .sub(/ran: [^)]+\)/, "ran: #{ran})")
      end

      # The frozen `tool-failure` composer (I15 A3): the frozen template
      # with the tool, the RAW exception class, and the tool's route-around.
      def tool_failure_refusal(tool, e)
        TOOL_FAILURE_TEXT % {tool: tool.to_s,
                             class: e.class.name.to_s.empty? ? "(anonymous class)" : e.class.name.to_s,
                             route: TOOL_FAILURE_ROUTES.fetch(tool.to_s, TOOL_FAILURE_DEFAULT_ROUTE)}
      end

      # The operator log, exactly once per failure (I15 A5): the tool, the
      # RAW class, the raw message, and the backtrace — ONE String to the
      # failure_log seam (default: the Console error line). Wrapped: a
      # logging failure can NEVER mask the frozen outcome or the audit row.
      def log_tool_failure(tool, e)
        backtrace = Array(e.backtrace)
        line = "#{tool} raised #{e.class.name}: #{e.message.to_s}\n" \
               "#{backtrace.empty? ? "(no backtrace)" : backtrace.join("\n")}"
        (@failure_log || DEFAULT_FAILURE_LOG).call(line)
      rescue StandardError
        nil # a broken log sink never masks the frozen line or the audit
      end

      def alerts?
        !@alerts.empty?
      end

      # ── the wrapped execution (the gem calls HarnessedTool#execute) ────

      def invoke(tool, audit_name:, **args)
        # Count FIRST (2026-12-06): every attempted call — a marker-arguments
        # refusal, a write-guard refusal, a deadline, a success — is a call the
        # model made. The publisher rides the runner's seam.
        @invocations += 1
        @on_start&.call(audit_name, @invocations)
        return tool_arguments_failure!(audit_name) if marker_arguments?(args)

        outcome = nil
        error_class = nil
        refused = false
        @conn.transaction do
          raw = begin
            # F4 (I20): the tool's own writes run in a SAVEPOINT nested in the
            # outer transaction — a server-side SQL failure inside the tool
            # rolls back to the savepoint and raises at its release, so these
            # rescue arms stay OUTSIDE the savepoint block and the audit!
            # below still lands in the healthy outer transaction (L8).
            @conn.transaction(savepoint: true) do
              guard_mutation! if tool.respond_to?(:mutates?) && tool.mutates?
              @budgeter&.tool_budget_check!(audit_name)
              with_deadline(audit_name, ran_description(tool, args)) { tool.execute(**args) }
            end
          rescue Kquest::Engine::Error => e # a refusal is an in-band teaching result, never a wedge
            refused = true
            error_class = e.error_class
            {error: e.message}
          rescue Fast::Completions::CancelledError, Async::Cancel
            raise # a cancel is never a tool result (FM-19; the batch re-raises)
          rescue ArgumentError
            raise # re-raises OUT of the batch — a dispatch-boundary defect is terminal
          rescue PG::CheckViolation, Sequel::CheckConstraintViolation => e
            # A database CHECK refused the write: TEACH, never dump raw PG
            # internals (uuids, row bytes) at the model — the 2026-11-28
            # live catch showed a PG::CheckViolation DETAIL row landing
            # verbatim in the transcript. The tools pre-validate their known
            # constraints (the range/containment laws teach at the tool);
            # this arm is the backstop for everything else — the constraint
            # NAME is the rule.
            refused = true
            error_class = "CONSTRAINT"
            {error: constraint_teaching(e)}
          rescue StandardError => e
            # The never-raw backstop (I15 A4, BACKLOG H0 — the 2026-11-30
            # operator ruling): any non-domain exception becomes ONE frozen
            # teaching line â the model never sees raw exception text. The
            # raw message + backtrace reach the operator log exactly once,
            # and ok: false lands through the unchanged audit! line below.
            refused = true
            # The RAW class stays in the census (H0). An ANONYMOUS class has
            # no name: a nil error_class violates ck_tool_calls_error_shape,
            # which threw the audit row (and with it the frozen line) out of
            # invoke — so it lands the census token the composer renders (the
            # operator-ruled I15 judge remedy).
            error_class = e.class.name || "(anonymous class)"
            log_tool_failure(audit_name, e)
            {error: tool_failure_refusal(audit_name, e)}
          end
          audit!(audit_name, args, raw, ok: !refused && error_class.nil?, error_class: error_class)
          outcome = raw
          @budgeter&.record_ingestion!(outcome)
        end
        apply_cap(outcome)
      end

      private

      # FM-11: a tool_call whose arguments finalize to the
      # ToolArgumentsFailure marker NEVER executes — the marker converts to
      # that call's is_error result carrying the marker message verbatim
      # (audited), and the model re-calls.
      def marker_arguments?(args)
        Fast::Completions::ToolArgumentsFailure.marker?(args)
      end

      def tool_arguments_failure!(audit_name)
        message = Fast::Completions::ToolArgumentsFailure::MESSAGE
        @conn.transaction do
          @ledger.record_tool_call!(tool: audit_name, args: {},
                                    result: {content: message, is_error: true},
                                    ok: false, error_class: "ToolArgumentsFailure")
        end
        {error: message}
      end

      private

      # FM-16 defense-in-depth: the write-guard recheck before every mutation
      # batch — a LOCK-FREE DETECTION scan (live_holder is a plain read: it
      # takes no row locks and holds none; exclusion is the quests-row
      # gates' job — see SessionSupervisor's lattice comment). A raise still
      # rolls the transaction back (nothing written) and surfaces the frozen
      # refusal; the per-tool granularity stays (defense in depth, now
      # lock-free and cheap).
      def guard_mutation!
        @write_guard&.call
        nil
      end

      # FM-04: the per-call deadline. The tool's task is cancelled past the
      # deadline (TERM → grace → liveness → KILL wherever subprocesses exist
      # — pgroup hygiene is the subprocess site's obligation); a USER cancel
      # (fired == false) passes through untouched — never a fake refusal.
      def with_deadline(tool_name, ran)
        task = Async::Task.current
        fired = false
        timer = task.async do
          deadline_sleep(@tool_timeout)
          fired = true
          task.cancel
        end
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        begin
          yield
        rescue Async::Cancel
          raise unless fired # the user's cancel is never a tool refusal

          raise Error.new(tool_deadline_refusal(tool_name, elapsed_s(started), ran),
                          error_class: "ToolDeadline")
        ensure
          timer.stop
        end
      end

      def deadline_sleep(seconds) = @deadline_sleeper ? @deadline_sleeper.call(seconds) : sleep(seconds)

      def elapsed_s(started)
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        elapsed.ceil
      end

      # What ran (the teaching refusal's ran segment): the tool's own
      # description of its invocation when it declares one, else the args.
      def ran_description(tool, args)
        return tool.ran_description(**args) if tool.respond_to?(:ran_description)

        args.reject { |k, _| k.to_s.start_with?("__") }.to_s[0, 120]
      end

      # The audit row (E-AUDIT/T-AUDIT): same transaction as the mutation,
      # refusals included, ok/error shape law per I01.
      def audit!(tool, args, raw, ok:, error_class:)
        shown_args = args.reject { |k, _| k.to_s.start_with?("__") }
        @ledger.record_tool_call!(
          tool: tool, op: args[:op],
          args: shown_args,
          result: audit_result(raw), ok: ok, error_class: error_class
        )
        rendered = audit_result(raw)
        @ledger.record_tool_result!(tool: tool, args: shown_args,
                                    content: rendered[:content], is_error: rendered[:is_error])
        @on_result&.call(tool, rendered[:content].to_s, rendered[:is_error] == true)
        nil
      end

      # Known CHECK constraints → their teaching; the map is EMPTY since the
      # byte-citation flip retired its one entry (the span-length CHECK died
      # with the span law — a live-looking teaching of a dead law is worse
      # than an empty map): everything gets the generic shape (the constraint
      # name IS the rule; the first line of the server message, never the
      # DETAIL row dump). The tools pre-validate their hot paths; this arm is
      # the backstop for everything else.
      CHECK_TEACHING = {}.freeze

      def constraint_teaching(e)
        name = (e.respond_to?(:constraint) && e.constraint) ||
               e.message.to_s[/violates check constraint "([^"]+)"/, 1]
        rule = CHECK_TEACHING[name] ||
               "the constraint name is the rule — adjust the call to satisfy it"
        "REFUSAL: CONSTRAINT: the database refused this write " \
        "(#{name}: #{e.message.to_s.split("\n").first}) — #{rule}"
      end

      # The model-visible result, verbatim: the gem renders Hash outcomes as
      # JSON content and {error:}-only outcomes as error content.
      def audit_result(raw)
        if raw.is_a?(Hash) && raw.keys == [:error]
          {content: raw[:error].to_s, is_error: true}
        elsif raw.is_a?(Hash)
          {content: JSON.generate(raw), is_error: false}
        else
          {content: raw.to_s, is_error: false}
        end
      end

      # Result caps: truncation WITH the teaching note, never silent (I04
      # §2.4 — the PoC's result-economy lesson).
      def apply_cap(outcome)
        if outcome.is_a?(Hash) && outcome.keys == [:error]
          return outcome if outcome[:error].to_s.bytesize <= @result_cap

          {error: outcome[:error].to_s.byteslice(0, @result_cap) + CAP_NOTE}
        elsif outcome.is_a?(String)
          return outcome if outcome.bytesize <= @result_cap

          outcome.byteslice(0, @result_cap) + CAP_NOTE
        else
          outcome
        end
      end

      # FM-12: unknown names are intercepted (the before hook fires for every
      # call, the gem's look-up happens after); the call routes to the sink
      # tool which returns the frozen refusal. 3 consecutive unknowns = a
      # wedge-guard alert (a stuck model, not a bad call).
      def intercept_unknown!(tool_call)
        name = tool_call[:name]
        # R1 (I60 D12): the dispatch alias resolves HERE — before any unknown
        # handling — because this is the only place a name can be rewritten
        # before the gem's lookup. A name in Kquest::Tools::DISPATCH_ALIASES
        # is rewritten to its canonical target, the unknown streak resets to
        # 0, and the method returns: the gem's own lookup then finds the
        # registered canonical tool and the audit row is written under the
        # REAL tool (ruling (c): an alias is never a registered row, so the
        # census's tool figure cannot move by one).
        if (target = Kquest::Tools::DISPATCH_ALIASES[name])
          if @names.key?(target)
            tool_call[:name] = target
            @unknown_streak = 0
            return
          end
          # the target is not registered THIS session (the registration is
          # the restriction): fall through to the unknown path, which names
          # the name the model actually called
        end

        if @names.key?(name)
          @unknown_streak = 0
          return
        end

        @unknown_streak += 1
        if @unknown_streak >= @alert_at
          alert = {type: "wedge_guard", tool: name.to_s,
                   message: "WEDGE-GUARD: #{@unknown_streak} consecutive unknown-tool calls " \
                            "(last: #{name.inspect}) — a stuck model, not a bad call; " \
                            "the session's legal surface teaches on every refusal"}
          @alerts << alert
          @watch&.signal(:unknown_tool_storm, alert[:message])
        end

        # The gem's Phase-A hook receives a FRESH tool_call Hash; rewriting
        # name/arguments here never touches the assistant history block
        # (arguments is replaced by reference, not mutated).
        tool_call[:name] = UnknownToolRefusal::NAME
        tool_call[:arguments] = (tool_call[:arguments] || {}).merge(UnknownToolRefusal::KEY => name.to_s)
        nil
      end
    end
  end
end

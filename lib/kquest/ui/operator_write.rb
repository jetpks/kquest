# frozen_string_literal: true

require "json"

module Kquest
  module Ui
    # The ONE operator-write door (I17 Part 0.1 / L13: same tools, same
    # constraints, same audit; I08 §5.2: "the steering session's own
    # tool_calls-shaped audit when it mutates graph state"). Every I17 write
    # action composes THIS module — no action hand-rolls a session, an audit,
    # or a guard. The session gate is the LANDED SessionSupervisor#launch
    # (FM-16: the FOR-UPDATE quests lock FIRST, the liveness check, the
    # refusal naming the holder session + driver); the audit is the LANDED
    # TranscriptLedger#record_tool_call! (the ONE audit writer, I01 §3.15 —
    # same transaction as the write); the write-guard recheck is the
    # supervisor's own write_guard_for(session). The only sessions write in
    # the UI is the ended_at stamp (end_session!, through the supervisor's
    # bank_session!), and the phases writes are the briefing round-1 mint
    # (open_session!, I01 DR-13) and the re-open mint (reopen!, I02 DR-18).
    # The I18 chat (the §8 amendment): the topic
    # questions are the CHAPTERS' own text (§S2 row 22's I50 re-point; the
    # `topic_questions` tool is gone), written by the agent through `propose`
    # and disposed of by the operator through `dispose`, with `edit` as the
    # operator's pen — this module adds the operator-turn ENQUEUE door
    # (enqueue_turn!, the ONLY [:briefing_turns] writer in the web tree) and
    # the dead-letter mark on sign-off (end_session!).
    #
    # The I19 grant-admin (the dashboard's workspace-admin WRITE half, Spec
    # Part 1): the writes are USER-scoped — no quest, no session — and every
    # landed audit ledger (tool_calls / quest_lifecycle_events / usage_events)
    # is quest-bound (NOT NULL FKs) and CANNOT carry them. The ruling (I19
    # Grounds §4.1/§5.4, the console_mute precedent class): the I02 ROWS are
    # the records — grants carry a REQUIRED note (who/why; the row's own
    # owner_user_id + granted_at carry who/when), workspace creation lands
    # created_by_user_id AND the creator's membership row in ONE transaction
    # (the frozen I02 fixture shape: the creator IS a member), membership
    # writes land joined_at. Renames, member removals, and revocations have
    # NO event carrier in the frozen model — the row's current state IS the
    # record (revocation IS row deletion: private = absence, the I02 law).
    # The two owner gates select by (id, owner) — nil means the action 404s
    # BEFORE any mutation (existence never leaked). Every refusal is a
    # teaching Kquest::Engine::Error the action renders 422 — the DB
    # CHECKs/FKs are the backstop, never the user-facing error. Zero-auto is
    # absolute: no spawn, no publish, no provider machinery anywhere here.
    module OperatorWrite
      # The supervisor is constructed per call over the shared conn (the
      # liveness registry is the supervisor's own class-level default).
      module_function

      def supervisor(conn)
        Kquest::Engine::SessionSupervisor.new(conn: conn)
      end

      # The shared OWNER gate (Grounds §5.1): the quest row selected by
      # (id, user_id) or nil. Actions 404 on nil BEFORE any prop assembly or
      # mutation — existence is never leaked (the I16 read surfaces keep
      # visible_quest?; writes are owner-only, day one).
      def owner_quest!(conn, user_id:, quest_id:)
        conn[:quests].where(id: quest_id, user_id: user_id).first
      end

      # The quest's LIVE operator interactive session, find-or-launch.
      # REUSE the open `sessions` row (ended_at IS NULL, driver 'operator')
      # when one exists — claimed into liveness so the write-guard answers
      # live for it; a DIFFERENT live holder (e.g. the orchestrator worker)
      # raises the supervisor's FROZEN write-guard refusal naming the holder
      # session + driver (FM-16) — actions render it 422 verbatim. Otherwise
      # MINT the binding phase row when the quest has none (`phases` insert:
      # kind decompose, round 1, attempt 1, state pending — I01 DR-13's
      # "decompose round 1, attempt 1" for pre-phase work) and launch through
      # the gate (mode interactive, driver operator). When the quest already
      # HAS phases, the session binds to the quest's LATEST phase row: the
      # report tools' schema law (fk_report_versions_phase pins
      # synthesis_phase_id to a kind-synthesis phase) makes the binding phase
      # the only shape the L13 report writes can land through. Returns the
      # session row (a Hash).
      #
      # `purpose:` is REQUIRED (I51 `briefing-pen`, note §2.10): the DOOR names
      # the contract that serves the session, and the REUSE path follows the
      # table below — this is where a door's purpose could otherwise be lost,
      # because find-or-launch answers with somebody else's session.
      #
      #   open session's purpose | briefing / repair door        | operator_write door
      #   -----------------------+-------------------------------+--------------------
      #   the same               | reuse (claimed into liveness) | reuse
      #   the other conversation | WriteGuard refusal (422)      | reuse
      #   operator_write         | ADOPT: set purpose = the door's| reuse
      #
      # A live CONVERSATION is never re-purposed — you cannot turn a repair into
      # a briefing under an open session (the supervisor's own refusal). An
      # inert `operator_write` session has no contract to reinterpret, so a
      # conversational door ADOPTS it (one column, same transaction) and the
      # graph/one-off doors in turn reuse any open operator session and never
      # re-purpose it: they need the gate, not a conversation. Without the
      # adoption arm, "add a need on the frontier" then "open the briefing"
      # would refuse the operator with a text about themselves holding the gate.
      def open_session!(conn, user:, quest:, purpose:)
        purpose = purpose.to_s
        sup = supervisor(conn)
        if (open = current_session(conn, quest_id: quest.fetch(:id)))
          sup.live_sessions << open.fetch(:id) # claim into liveness (every reuse arm)
          return reuse!(conn, open: open, purpose: purpose, quest_id: quest.fetch(:id), sup: sup)
        end

        # No operator session: a live holder of ANY other session is the
        # one-writer law — refuse with the supervisor's own words (FM-16).
        if (holder = sup.live_holder(quest.fetch(:id)))
          raise Kquest::Engine::Error.new(
            sup.write_guard_refusal(quest_id: quest.fetch(:id), session_id: holder[:id],
                                    driver: holder[:driver]),
            error_class: "WriteGuard"
          )
        end

        phase = conn[:phases].where(quest_id: quest.fetch(:id))
                             .order(Sequel.desc(:created_at), Sequel.desc(:id)).first ||
                mint_round_one_phase!(conn, user_id: user.fetch(:id), quest_id: quest.fetch(:id))
        model = model_for(conn, quest, "decompose")
        session_id = sup.launch(
          user_id: user.fetch(:id), quest_id: quest.fetch(:id), phase_id: phase.fetch(:id),
          mode: "interactive", driver: "operator", model: model, purpose: purpose
        )
        conn[:sessions].where(id: session_id).first
      end

      # The reuse table's three arms (see `open_session!`): the same purpose
      # reuses; an inert `operator_write` row is ADOPTED by a conversational
      # door (one column, its own transaction — the row had no contract to
      # reinterpret); a live session of the OTHER conversation is the
      # supervisor's frozen WriteGuard refusal, verbatim (you cannot turn a
      # live conversation into a different one). An `operator_write` door
      # reuses anything and re-purposes nothing.
      def reuse!(conn, open:, purpose:, quest_id:, sup:)
        held = open.fetch(:purpose).to_s
        return open if held == purpose # the same contract — and operator_write on operator_write
        return open if purpose == "operator_write" # an inert door needs the GATE, not a conversation
        return adopt!(conn, open: open, purpose: purpose) if held == "operator_write" # ADOPT

        raise Kquest::Engine::Error.new(
          sup.write_guard_refusal(quest_id: quest_id, session_id: open.fetch(:id), driver: "operator"),
          error_class: "WriteGuard"
        )
      end

      def adopt!(conn, open:, purpose:)
        conn.transaction do
          conn[:sessions].where(id: open.fetch(:id)).update(purpose: purpose)
        end
        open.merge(purpose: purpose)
      end

      # The open operator session row or nil (read-only — the briefing/write
      # actions 422 with a teaching refusal when a required session is absent).
      # `purpose:` nil keeps the every-purpose find (readers); a purpose filters
      # (the briefing turn/pen doors ask for THEIR contract).
      def current_session(conn, quest_id:, purpose: nil)
        dataset = conn[:sessions].where(quest_id: quest_id, driver: "operator", ended_at: nil)
        dataset = dataset.where(purpose: purpose.to_s) if purpose
        dataset.order(Sequel.desc(:started_at), Sequel.desc(:id)).first
      end

      # ── THE TURN GATE (I58 `pen-turn-and-fold`, ENTRY 2 — BRIEF §6 L20:
      # the skeleton is one artefact fully editable by either party ON THEIR
      # TURN; L15: the agent proposes, the operator disposes) ─────────────
      #
      # The operator's turn, stated once: no `enqueued` `briefing_turns` row
      # for the session (`enqueue_turn!` is the web tree's only writer of one
      # — an `enqueued` row IS a turn of the operator's the agent has not
      # begun), AND the session's last PAGE line through the ONE reader is
      # `final` (the agent's reply is in) OR the session has no page lines of
      # its own (fresh — the reopened briefing's shape and the one-off doors').
      # The reader is BriefingTranscript, the page's own parser; `cap: 1` is
      # passed explicitly so the gate reads no config row; a tool-call-only
      # `final` (the gem's tool-turn terminal) is dropped by the reader
      # exactly as the page drops it — the RAW blob's last type says nothing
      # the page would contradict.

      # The predicate: reads exactly two things — the session's `enqueued`
      # rows and its last PAGE line (`cap: 1`) — and nothing else. No
      # `chapters` row, no count, no θ, no `quests.state`. An unreadable
      # transcript is the reader's own error, never a silent pass.
      def operators_turn?(conn, session:)
        return false unless conn[:briefing_turns]
                            .where(session_id: session.fetch(:id), state: "enqueued").empty?

        lines = Kquest::Ui::BriefingTranscript.for_session(conn, session, cap: 1).fetch(:lines)
        lines.empty? || lines.last.fetch(:kind) == "final"
      end

      # The gate `write!` calls (ONE line inside the transaction, after the
      # landed WriteGuard, before the tool is built): raises the teaching
      # refusal WITHOUT an audit row when it is not the operator's turn — no
      # tool call was made, and the refusal names which condition held. The
      # class comes from the fixture (Texts.error_class), never a Ruby copy.
      # The verb and its args are in hand and this entry's predicate reads
      # neither. THE ENTRY 3 SEAM — TAKEN (I59 `rivals` §S1.7, D8): the ONE
      # exception the amendment carved out is stated directly under this
      # line, exactly where the seam was designed — `dispose` with
      # `disposition=accept|reject` is lawful ON the operator's own turn
      # (the pen's door mid-turn), keyed on the verb and the disposition
      # ONLY: `dispose`'s own `not-proposed` check precedes every write, so
      # the only rows this early return can admit are `proposed` ones. It
      # never needed a change to the predicate (`operators_turn?`), a move
      # of this call, a second call site, or a widening of the unaudited set.
      def operators_turn_gate!(conn, session:, tool_name:, args:)
        return if operator_disposal?(tool_name, args)
        return if operators_turn?(conn, session:)

        why = if conn[:briefing_turns].where(session_id: session.fetch(:id),
                                             state: "enqueued").empty?
                "the agent's reply is not in yet"
              else
                "your turn is still enqueued"
              end
        raise Kquest::Engine::Error.new(
          Kquest::Tools::Texts.refusal("harness", "turn-guard", why: why),
          error_class: Kquest::Tools::Texts.error_class("harness", "turn-guard")
        )
      end

      # ── THE ONE-WRITER CARVE-OUT (I59 `rivals` §S1.7; the ENTRY 3
      # amendment: the `dispose` verb on `proposed` rows is lawful while an
      # orchestrator session is live, through the audited funnel, by a path
      # that never undoes the landed gates) ────────────────────────────

      # ONE predicate, the carve-out's whole law: `dispose` ∧
      # `disposition ∈ {accept, reject}` — stated in TWO places that share
      # it: the turn gate's ONE early `return if` (above, so the pen's own
      # door is lawful mid-turn) and the gate-free arm `dispose_staged!`
      # (the console's door). Keyed on the verb and the disposition ONLY —
      # `dispose`'s own `not-proposed` check (`dispose.rb`) precedes every
      # write, so the only rows this law can write are `proposed` rows;
      # `retire`/`restore` are a chapter's lifecycle (a pen write on the
      # work) and are NOT disposals of staged rows.
      def operator_disposal?(tool_name, args)
        tool_name == "dispose" && %w[accept reject].include?(args[:disposition].to_s.strip)
      end

      # ONE Sequel transaction: the write-guard recheck (the FM-16 defense in
      # depth), then the LANDED tool. A tool refusal-that-teach
      # (Kquest::Engine::Error) is audited ok=false (the tool's census rule-id
      # as error_class) and returned as {ok: false, outcome:, error_class:} —
      # the action maps it to 422 carrying the refusal text. The pre-tool
      # refusals are returned WITHOUT an audit row: no tool call was made
      # (the write-guard's words are above; the turn gate's are the comment
      # on `operators_turn_gate!`).
      def write!(conn, session:, tool_name:, args:)
        sup = supervisor(conn)
        funnel(conn, session: session, tool_name: tool_name, args: args) do
          sup.write_guard_for(session).call
          operators_turn_gate!(conn, session: session, tool_name: tool_name, args: args)
        end
      end

      # THE FUNNEL'S AUDITED SEGMENT (I59 §S1.7 — `write!`'s body from
      # `ledger = …` extracted BYTE-FOR-BYTE): ONE transaction {the caller's
      # gates (a block), build, execute, record_tool_call!(… ok: true)}, the
      # rescue returning a pre-tool refusal (WriteGuard/TURN-GUARD) UNAUDITED
      # and a tool refusal AUDITED ok=false, the else {ok: true, …}.
      # `write!` passes its two gate lines as the block — the guard first,
      # the gate second, inside the one transaction: the landed law.
      # `dispose_staged!` passes NO block — the carve-out's gate-free arm
      # carries the SAME audit. PRIVATE: `write!` and `dispose_staged!` are
      # its only public doors (one audit writer, I08 §5.2).
      def funnel(conn, session:, tool_name:, args:, &gates)
        result = nil
        begin
          conn.transaction do
            gates&.call
            ledger = Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
            tool = Kquest::Tools.build(tool_name, conn: conn, session: session,
                                                   ledger: ledger, config: Kquest::Tools.config(conn))
            result = tool.execute(**args)
            ledger.record_tool_call!(tool: tool_name, args: args,
                                     result: {content: result, is_error: false}, ok: true)
          end
        rescue Kquest::Engine::Error => e
          # The PRE-TOOL refusals, one set: the WriteGuard (FM-16) names the
          # OTHER holder session (the holder's own ledger is the record —
          # I08 §5.2: not a second ledger); the TURN-GUARD names the turn.
          # Both are returned WITHOUT an audit row — no tool call was made —
          # and neither sentence is spelled here: the rescue names the CLASS
          # TOKENS only (the words live in the fixture).
          if %w[WriteGuard TURN-GUARD].include?(e.error_class)
            return {ok: false, outcome: e.message, error_class: e.error_class}
          end

          # A refusal-that-teach from the tool: the tool's own words, audited
          # ok=false in ONE transaction (refusal paths precede any write, so
          # the unwound transaction's rollback is empty and this audit
          # commit is the whole effect).
          conn.transaction do
            Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
                                             .record_tool_call!(tool: tool_name, args: args,
                                                                result: {content: e.message, is_error: true},
                                                                ok: false, error_class: e.error_class)
          end
          {ok: false, outcome: e.message, error_class: e.error_class}
        else
          {ok: true, outcome: result, error_class: nil}
        end
      end
      private_class_method :funnel

      # THE GATE-FREE AUDITED ARM (the amendment's second path — lawful
      # wherever the holder IS visible, because the verb and the disposition
      # name the only rows it can write): NO WriteGuard, NO turn gate — the
      # SAME funnel, the SAME audit. The console's one door composes this
      # and nothing else; it is the only public door beside `write!`.
      # Anything but a disposal of a staged row raises ArgumentError — a
      # programmer error the door makes unreachable.
      def dispose_staged!(conn, user:, quest:, args:)
        unless operator_disposal?("dispose", args)
          raise ArgumentError,
                "dispose_staged! is the staged-proposals disposal arm: dispose with " \
                "disposition=accept|reject only — retire/restore are the briefing pen's"
        end

        funnel(conn, session: disposal_session!(conn, user: user, quest: quest),
               tool_name: "dispose", args: args)
      end

      # THE DISPOSAL SESSION (D10): reuse the quest's OPEN operator session
      # of ANY purpose when one exists (read-only — the audit row is its;
      # no claim, no purpose change), otherwise mint an INERT
      # `operator_write` row WITHOUT `launch` and WITHOUT a liveness claim —
      # bound exactly as `open_session!` binds (the quest's latest phase,
      # else the decompose round-1 mint; the quest's own model; interactive;
      # operator). An unclaimed row is invisible to `live_holder` in every
      # process (the gate answers the registry), so the orchestrator's next
      # launch is as open as it was; the reaper never reaps an operator row
      # (DR-04); a later door's reuse claims it; the sign-off ends it.
      def disposal_session!(conn, user:, quest:)
        if (open = current_session(conn, quest_id: quest.fetch(:id)))
          return open
        end

        phase = conn[:phases].where(quest_id: quest.fetch(:id))
                             .order(Sequel.desc(:created_at), Sequel.desc(:id)).first ||
                mint_round_one_phase!(conn, user_id: user.fetch(:id), quest_id: quest.fetch(:id))
        model = model_for(conn, quest, "decompose")
        session_id = conn[:sessions].insert(
          user_id: user.fetch(:id), quest_id: quest.fetch(:id), phase_id: phase.fetch(:id),
          mode: "interactive", driver: "operator", model: model, purpose: "operator_write"
        )
        conn[:sessions].where(id: session_id).first
      end

      # The `tool_calls`-shaped audit for writes with NO landed tool (I08
      # §5.2's own words) — the same ledger method, one call, in the CALLER's
      # transaction. NEVER a second audit writer.
      def record!(conn, session:, tool:, args:, result:, ok:, error_class: nil)
        Kquest::Engine::TranscriptLedger.new(conn: conn, session: session)
                                         .record_tool_call!(tool: tool, args: args, result: result,
                                                            ok: ok, error_class: error_class)
        nil
      end

      # ENQUEUE one operator chat turn (I18 the §8 amendment; Spec Part 2.1):
      # ONE [:briefing_turns] insert (state `enqueued`) with the per-session
      # `seq` (max+1 — the record_tool_call! pattern). The ONLY briefing_turns
      # writer in the web tree; NO provider machinery, no spawn, no publish
      # (BRIEF §3 zero-auto — the row IS the operator turn's durable record;
      # the WORKER consumes and executes). A blank body refuses teaching
      # BEFORE the insert (the CHECK law taught as a 422-class refusal the
      # action renders; ck_briefing_turns_body_nonempty is the backstop).
      def enqueue_turn!(conn, session:, body:)
        text = body.to_s.strip
        if text.empty?
          raise Kquest::Engine::Error,
                "the message is empty — write the operator turn you want the agent to " \
                "address; an empty message teaches, it never enqueues"
        end
        seq = conn[:briefing_turns].where(session_id: session.fetch(:id)).max(:seq).to_i + 1
        conn[:briefing_turns].insert(
          user_id: session.fetch(:user_id), quest_id: session.fetch(:quest_id),
          session_id: session.fetch(:id), seq: seq, body: text
        )
        seq
      end

      # Stamps `ended_at` on the open operator session — the DR-04 sign-off /
      # the console attach end. Raises the teaching refusal when none is open
      # (the action renders 422). The stamp rides the supervisor's own
      # bank_session! (ended_at + the liveness release — one landed writer).
      # The DEAD-LETTER MARK (I18 Spec Part 2.1 + the banked-session edge,
      # PH0-CU-1): the quest's operator sessions' still-`enqueued` turns flip
      # `skipped` — ONE UPDATE, same door. Keyed to the QUEST's operator
      # sessions (not just the one being ended) because a governor-banked
      # session (the engine's own bank_session! path) closes the row WITHOUT
      # this door, and its leftover enqueued turns can never be consumed
      # afterwards; the next sign-off is the only lawful door that reaches
      # them. An ended session never consumes; the page shows the turns
      # unsent, never silently dropped.
      def end_session!(conn, quest_id:)
        session = current_session(conn, quest_id: quest_id)
        unless session
          raise Kquest::Engine::Error,
                "no open operator session on quest #{quest_id} — the sign-off ends a LIVE " \
                "briefing session (open one first)"
        end
        supervisor(conn).bank_session!(session_id: session.fetch(:id))
        dead_letter_turns!(conn, quest_id: quest_id)
        session
      end

      # The briefing's TERMINUS (I51 `briefing-pen`, note §2.6, Spec §S1.3):
      # ONE transaction of SESSION writes and NOTHING else — the two stamps
      # (`ended_at` through the landed `bank_session!`, `finalized_at` from the
      # DATABASE's `now()`, which is the transaction's start and therefore
      # `<= ended_at`: `ck_sessions_finalized` is the proof the two clocks
      # cannot invert) and the quest-keyed dead letter of still-`enqueued`
      # turns. No `quests` row, no `phases`, no `chapters`, no report version —
      # Finalize ACCEPTS the skeleton, it does not re-run the briefing. Since I55
      # the terminus ALSO writes the PROMISE: one
      # `report_baselines` row and its `v000-baseline-…` artifact, stored inside
      # this same transaction (blob before row) because this command is called
      # from more than the slice's door — a hook in the action would leave a
      # Finalize that writes no promise (§S4/§S5, F-55.2) — and a store failure
      # refuses the whole Finalize rather than leaving a stamp over a missing
      # artifact. The four preconditions are the four refusals, each teaching,
      # and each writes nothing.
      #
      # The empty-accepted-set guard is a ZERO, never a ceiling (note §2.2
      # forbids a count cap): a finalized skeleton with nothing accepted owes
      # nothing (BRIEF §6 L3), which routes straight past the build
      # (`decompose phase_complete v_unbuilt_chapters > 0` cannot match), so the
      # door refuses the one shape that would look like a hand-off and be none.
      # The same door finalizes a skeleton of sixty accepted chapters.
      #
      # The four preconditions and their wording live in `Queries::BriefingState`
      # (`#finalize_refusal`) — the SAME read the briefing page's `can_finalize`
      # renders, so the door and the page cannot say different things. This module
      # reads no `chapters` row of its own (Spec §S1.4's one reader).
      def finalize_briefing!(conn, quest_id:, user:)
        state = Kquest::Queries::BriefingState.new(conn: conn)
        finalized = nil
        conn.transaction do
          if (refusal = state.finalize_refusal(quest_id: quest_id))
            raise Kquest::Engine::Error, refusal
          end

          session = state.open_session(quest_id: quest_id)
          # THE PROMISE (§S4). The artifact is stored before its row, inside this
          # transaction: a committed Finalize has exactly one baseline row and exactly
          # one object, and a store failure aborts the whole Finalize (`finalized_at`
          # stays NULL). First wins — a later briefing's Finalize finds the row and
          # writes no second one.
          Kquest::Queries::ReportBaseline.write!(conn, quest_id: quest_id,
                                                       session_id: session.fetch(:id))
          supervisor(conn).bank_session!(session_id: session.fetch(:id))
          dead_letter_turns!(conn, quest_id: quest_id)
          conn[:sessions].where(id: session.fetch(:id))
                         .update(finalized_at: Sequel.lit("now()"))
          finalized = conn[:sessions].where(id: session.fetch(:id)).first
        end
        finalized
      end

      # The dead-letter mark (I18 Spec Part 2.1 + the banked-session edge):
      # the QUEST's operator sessions' still-`enqueued` turns flip `skipped` —
      # ONE UPDATE. Keyed to the QUEST (not just the session being ended)
      # because a governor-banked session closes its row without this door, and
      # its leftover enqueued turns can never be consumed afterwards.
      def dead_letter_turns!(conn, quest_id:)
        conn[:briefing_turns]
          .where(session_id: conn[:sessions].where(quest_id: quest_id,
                                                   driver: "operator").select(:id),
                 state: "enqueued")
          .update(state: "skipped")
      end

      # ── I19 grant-admin doors (the dashboard's workspace-admin WRITE half;
      # Spec Part 1) ──────────────────────────────────────────────────────

      # The workspace name slug law (ck_workspaces_name) — the teaching text
      # quotes it verbatim.
      WORKSPACE_NAME_LAW = '^[a-z0-9][a-z0-9-]{0,63}$'

      # The workspace row selected by (id, created_by_user_id) or nil — the
      # owner_quest! shape over I02's workspaces. Ownership IS admin: the
      # model has no other workspace role. Actions 404 on nil BEFORE any prop
      # assembly or mutation — existence never leaked (the I17 Finding-2
      # posture).
      def owned_workspace!(conn, user_id:, workspace_id:)
        conn[:workspaces].where(id: workspace_id, created_by_user_id: user_id).first
      end

      # The grant row selected by (id, owner_user_id) or nil — the same
      # posture over I02's resource_grants, ANY scope: the row is the
      # operator's own.
      def owned_grant!(conn, user_id:, grant_id:)
        conn[:resource_grants].where(id: grant_id, owner_user_id: user_id).first
      end

      # CREATE WORKSPACE: the workspaces row (created_by_user_id = the
      # operator) AND the creator's workspace_members row in ONE transaction
      # (the frozen I02 fixture shape — the creator IS a member; membership
      # is the read primitive, ownership the admin primitive). Teaching
      # FIRST (refusal paths precede any write): blank name, the slug law
      # (ck_workspaces_name), the GLOBAL uniqueness (uq_workspaces_name).
      def create_workspace!(conn, user:, name:)
        name = name.to_s.strip
        raise Kquest::Engine::Error, "name is required" if name.empty?
        unless name.match(/\A[a-z0-9][a-z0-9-]{0,63}\z/)
          raise Kquest::Engine::Error,
                "name must match '#{WORKSPACE_NAME_LAW}' — a lowercase slug, 1-64 chars " \
                "(ck_workspaces_name)"
        end
        if conn[:workspaces].where(name: name).first
          raise Kquest::Engine::Error,
                "a workspace named '#{name}' already exists — uq_workspaces_name is global; " \
                "pick another slug"
        end
        created = nil
        conn.transaction do
          workspace_id = conn[:workspaces].insert(name: name,
                                                  created_by_user_id: user.fetch(:id))
          conn[:workspace_members].insert(workspace_id: workspace_id,
                                          user_id: user.fetch(:id))
          created = conn[:workspaces].where(id: workspace_id).first
        end
        created
      end

      # RENAME WORKSPACE: the same three teaching classes; the uniqueness
      # check EXCLUDES this workspace's own id (renaming to its own name is
      # a no-op success, not a refusal). The who is pinned by the owner
      # gate; the frozen model has no rename-event carrier (I19 Grounds
      # §4.1) — the row's current name IS the state.
      def rename_workspace!(conn, user:, workspace:, name:)
        name = name.to_s.strip
        raise Kquest::Engine::Error, "name is required" if name.empty?
        unless name.match(/\A[a-z0-9][a-z0-9-]{0,63}\z/)
          raise Kquest::Engine::Error,
                "name must match '#{WORKSPACE_NAME_LAW}' — a lowercase slug, 1-64 chars " \
                "(ck_workspaces_name)"
        end
        if conn[:workspaces].where(name: name).exclude(id: workspace.fetch(:id)).first
          raise Kquest::Engine::Error,
                "a workspace named '#{name}' already exists — uq_workspaces_name is global; " \
                "pick another slug"
        end
        renamed = nil
        conn.transaction do
          conn[:workspaces].where(id: workspace.fetch(:id)).update(name: name)
          renamed = conn[:workspaces].where(id: workspace.fetch(:id)).first
        end
        renamed
      end

      # ADD MEMBER: the grantee user by users.handle (the unique slug).
      # Teaching: unknown handle; duplicate membership (X40's refusal —
      # pk_workspace_members — taught BEFORE the insert). joined_at defaults
      # to now — the when-carrier.
      def add_workspace_member!(conn, user:, workspace:, handle:)
        handle = handle.to_s.strip
        member = conn[:users].where(handle: handle).first
        unless member
          raise Kquest::Engine::Error,
                "no user with handle '#{handle}' — members are added by handle " \
                "(users.handle, the unique slug)"
        end
        if conn[:workspace_members].where(workspace_id: workspace.fetch(:id),
                                          user_id: member.fetch(:id)).first
          raise Kquest::Engine::Error,
                "'#{handle}' is already a member of #{workspace.fetch(:name)} — one membership " \
                "per (workspace, user) (pk_workspace_members)"
        end
        added = nil
        conn.transaction do
          conn[:workspace_members].insert(workspace_id: workspace.fetch(:id),
                                          user_id: member.fetch(:id))
          added = conn[:workspace_members].where(workspace_id: workspace.fetch(:id),
                                                 user_id: member.fetch(:id)).first
        end
        added
      end

      # REMOVE MEMBER: not-a-member is the teaching refusal (the
      # mute-remove shape — "nothing to remove"). Deleting the creator's own
      # membership is lawful (no creator-membership invariant in the frozen
      # schema; created_by admin rights are unaffected — membership is the
      # read primitive only).
      def remove_workspace_member!(conn, user:, workspace:, handle:)
        handle = handle.to_s.strip
        member = conn[:users].where(handle: handle).first
        row = member && conn[:workspace_members].where(workspace_id: workspace.fetch(:id),
                                                       user_id: member.fetch(:id)).first
        unless row
          raise Kquest::Engine::Error,
                "'#{handle}' is not a member of #{workspace.fetch(:name)} — nothing to remove"
        end
        conn.transaction do
          conn[:workspace_members].where(workspace_id: workspace.fetch(:id),
                                         user_id: member.fetch(:id)).delete
        end
        nil
      end

      # The (urn, owner) source lookup the grant doors share — the composite
      # FK fk_resource_grants_source (source_id, owner_user_id) pins
      # ownership; looking up by (urn, user_id) BEFORE any insert teaches
      # the X38 class instead of 500ing on the FK.
      def owned_source!(conn, user_id:, urn:)
        conn[:sources].where(urn: urn.to_s.strip, user_id: user_id).first
      end

      # GRANT TO WORKSPACE: the source MUST be the operator's own (the X38
      # class taught, never 500'd), the note is REQUIRED (the mute's
      # REQUIRED-reason law — the row records who/why), and a duplicate
      # (source → this workspace) is taught (NO schema unique exists on
      # (source, grantee) — duplicate grant rows are schema-legal; the door
      # keeps the ledger honest rows-for-grants-issued). The exactly-one
      # grantee shape is fixed by THIS insert (one grantee column set) —
      # X35/X36/X37 are structurally unreachable through the door.
      def create_workspace_grant!(conn, user:, workspace:, source_urn:, note:)
        note = note.to_s.strip
        source = owned_source!(conn, user_id: user.fetch(:id), urn: source_urn)
        unless source
          raise Kquest::Engine::Error,
                "no source with urn '#{source_urn.to_s.strip}' owned by you — grants are " \
                "owner-only (fk_resource_grants_source pins the source's owner)"
        end
        if note.empty?
          raise Kquest::Engine::Error,
                "a note is required — the grant records who/why, never a silent visibility change"
        end
        if conn[:resource_grants].where(source_id: source.fetch(:id),
                                        grantee_workspace_id: workspace.fetch(:id)).first
          raise Kquest::Engine::Error,
                "source '#{source_urn.to_s.strip}' is already granted to " \
                "#{workspace.fetch(:name)} — revoke that grant first if you mean to change it"
        end
        grant_id = nil
        conn.transaction do
          grant_id = conn[:resource_grants].insert(
            owner_user_id: user.fetch(:id), source_id: source.fetch(:id),
            grantee_workspace_id: workspace.fetch(:id), is_public: false, note: note
          )
        end
        conn[:resource_grants].where(id: grant_id).first
      end

      # GRANT PUBLIC: the same source/note teaching; the duplicate class is
      # the source's EXISTING public grant (the ladder's bool_or aggregates
      # duplicates away, so the door refuses a second one first).
      def create_public_grant!(conn, user:, source_urn:, note:)
        note = note.to_s.strip
        source = owned_source!(conn, user_id: user.fetch(:id), urn: source_urn)
        unless source
          raise Kquest::Engine::Error,
                "no source with urn '#{source_urn.to_s.strip}' owned by you — grants are " \
                "owner-only (fk_resource_grants_source pins the source's owner)"
        end
        if note.empty?
          raise Kquest::Engine::Error,
                "a note is required — the grant records who/why, never a silent visibility change"
        end
        if conn[:resource_grants].where(source_id: source.fetch(:id), is_public: true).first
          raise Kquest::Engine::Error,
                "source '#{source_urn.to_s.strip}' already has a public grant — revoke it " \
                "first if you mean to change it"
        end
        grant_id = nil
        conn.transaction do
          grant_id = conn[:resource_grants].insert(
            owner_user_id: user.fetch(:id), source_id: source.fetch(:id),
            grantee_user_id: nil, grantee_workspace_id: nil, is_public: true, note: note
          )
        end
        conn[:resource_grants].where(id: grant_id).first
      end

      # REVOKE: the grant row is the operator's own (the action gated via
      # owned_grant!; ANY scope — user, workspace, public). Deletion =
      # private-or-lower (the I02 absence-law): the ladder re-derives on the
      # next read. ONE transaction, no teaching class beyond the action's
      # 404 gate.
      def revoke_grant!(conn, user:, grant:)
        conn.transaction do
          conn[:resource_grants].where(id: grant.fetch(:id)).delete
        end
        nil
      end


      # The binding decompose round-1 phase (I01 DR-13): kind decompose,
      # round 1, attempt 1, state pending — minted ONLY when the quest has no
      # phase rows at all. A phases write this module owns, beside the
      # re-open mint (reopen!, I02 DR-18).
      def mint_round_one_phase!(conn, user_id:, quest_id:)
        phase_id = conn[:phases].insert(user_id: user_id, quest_id: quest_id,
                                        kind: "decompose", round_no: 1, attempt_no: 1,
                                        state: "pending")
        conn[:phases].where(id: phase_id).first
      end

      # ── the re-open door (quest restructure stage 2, I-0 `reopen`; I02
      # DR-18 — operator ruling 2026-12-02: "complete -> active should be a
      # logged law amendment. the system should support the work, not bind
      # it, and an operator wanting to move a quest from complete to active
      # is valid.") ─────────────────────────────────────────────────────────
      #
      # The phase kinds the LAW admits — I68 `router-cutover`: the kind CHECK is retired
      # with the routing tables and the vocabulary is CODE (`Kquest::Routing::Vocabulary::
      # PHASE_KINDS`, the one source of truth), so a kind a later arc admits is
      # re-openable with no change here. The user-facing refusal strings keep the
      # `ck_phases_kind:` label BYTE-IDENTICAL (the operator's own name for the law).
      def phase_kinds(_conn)
        # Kquest::Routing rides lazy in this file (the section_review precedent): load the
        # vocabulary before the door reads it — the re-open mint is the first reader.
        unless defined?(Kquest::Routing::Vocabulary)
          require_relative "../routing/vocabulary"
        end
        Kquest::Routing::Vocabulary::PHASE_KINDS.dup
      end

      # What the operator does INSTEAD, by the quest's actual state (the
      # never-raw law: the refusal names the state and the next step).
      REOPEN_NEXT_STEP = {
        "active" => "it is already running — there is nothing to re-open",
        "paused" => "resume it instead (POST /quests/%<quest_id>s/console/resume)",
        "stopped" => "restart it instead (POST /quests/%<quest_id>s/console/restart)",
        "archived" => "archive is the freeze — a re-open never leaves it; " \
                      "continue the work in a new quest"
      }.freeze

      # RE-OPEN a COMPLETED quest: the ledgered `complete → active` pair plus
      # the phase the work resumes onto, in ONE for_update transaction —
      # (1) the `phases` row (kind = the operator's, round_no = that kind's
      # count + 1, state pending — the runner's own enter_phase! insert,
      # performed by the door because the runner is NOT touched: the resume
      # path evaluates phase_complete from the LATEST phase, and a completed
      # quest's latest phase is `verification`, so without the mint
      # `verification → quest-done` fires again and the quest bounces back
      # to complete); (2) quests.state = 'active'; (3) ONE
      # quest_lifecycle_events row (actor 'operator', no verification phase,
      # no archive counts, no fingerprint — the archive pairs bind archive
      # targets only). Teaching refusals (Kquest::Engine::Error, the action
      # renders 422) precede every write or roll the whole transaction back:
      # a quest that is not `complete` (naming the state and the door that
      # fits it), a kind ck_phases_kind does not admit, a LIVE session
      # holding the quest (the supervisor's frozen write-guard words).
      # Reports are never touched. Returns the minted phase row.
      def reopen!(conn, user:, quest_id:, kind:, note: nil)
        kind = kind.to_s.strip
        kinds = phase_kinds(conn)
        if kind.empty?
          raise Kquest::Engine::Error,
                "kind is required — name the phase kind the quest re-opens onto " \
                "(ck_phases_kind: #{kinds.join(', ')})"
        end
        unless kinds.include?(kind)
          raise Kquest::Engine::Error,
                "'#{kind}' is not a phase kind this quest's schema admits " \
                "(ck_phases_kind: #{kinds.join(', ')}) — re-open onto one of those"
        end
        why = note.to_s.strip
        sup = supervisor(conn)
        conn.transaction do
          quest = conn[:quests].where(id: quest_id).for_update.first
          state = quest && quest.fetch(:state)
          unless state == "complete"
            next_step = REOPEN_NEXT_STEP.fetch(state, "no door fits this state")
            raise Kquest::Engine::Error,
                  "quest is not complete (state #{state.inspect}) — the re-open door " \
                  "is the ledgered complete → active pair; " \
                  "#{format(next_step, quest_id: quest_id)}"
          end
          if (holder = sup.live_holder(quest_id))
            raise Kquest::Engine::Error.new(
              sup.write_guard_refusal(quest_id: quest_id, session_id: holder[:id],
                                      driver: holder[:driver]) +
              " — end the session first (the hand-off is explicit)",
              error_class: "WriteGuard"
            )
          end
          round = conn[:phases].where(quest_id: quest_id, kind: kind).count + 1
          phase_id = conn[:phases].insert(user_id: quest.fetch(:user_id), quest_id: quest_id,
                                          kind: kind, round_no: round, state: "pending")
          conn[:quests].where(id: quest_id).update(state: "active")
          ledger = "ui reopen door — operator #{user.fetch(:username)} — complete → active; " \
                   "minted #{kind} round #{round} (pending — the door mints because the " \
                   "runner's resume path would bounce verification → quest-done)"
          ledger += " — why: #{why}" unless why.empty?
          conn[:quest_lifecycle_events].insert(
            user_id: user.fetch(:id), quest_id: quest_id,
            from_state: "complete", to_state: "active", actor: "operator",
            occurred_at: Time.now, note: ledger
          )
          conn[:phases].where(id: phase_id).first
        end
      end

      # The θ → entry-kind read (I47 `theta-replaces-mode`; BRIEF §6 L5, §4.1):
      # the kind a completed quest re-opens onto is the work kind the resolved
      # θ's BAND enters — read from Kquest::Queries::Theta::BAND, the ONE
      # place a θ becomes a kind, so the door and the boundary hand-off cannot
      # disagree (AC3/AC4). A θ outside the dial still yields nil — the
      # console says so; it never picks a kind.
      def reopen_kind_for(theta)
        Kquest::Queries::Theta::BAND.dig(theta.to_s, :kind)
      end

      # The θ and `stop` values the DATABASE's law admits, read from the live
      # `ck_quests_theta` / `ck_quests_stop` definitions — the CHECKs are the
      # one source of truth (the phase_kinds twin), so the create door's
      # validation never carries a Ruby list a later migration would have to
      # chase (I21's law, carried to the dial by I47).
      THETAS_SQL = <<~SQL.freeze
        SELECT pg_get_constraintdef(oid) AS def
        FROM pg_constraint
        WHERE conname = 'ck_quests_theta' AND conrelid = 'quests'::regclass
      SQL

      STOPS_SQL = <<~SQL.freeze
        SELECT pg_get_constraintdef(oid) AS def
        FROM pg_constraint
        WHERE conname = 'ck_quests_stop' AND conrelid = 'quests'::regclass
      SQL

      def thetas(conn)
        check_values(conn, THETAS_SQL)
      end

      def stops(conn)
        check_values(conn, STOPS_SQL)
      end

      def check_values(conn, sql)
        row = conn.fetch(sql).first
        row ? row[:def].scan(/'([a-z0-9-]+)'::text/).flatten : []
      end

      # The routing map names the model per phase kind (the runner's own
      # read); the operator session's fallback model is the literal
      # "operator" (the session row's model column is CHECK-nonempty only).
      def model_for(conn, quest, kind)
        config = quest.fetch(:model_config)
        config = JSON.parse(config) if config.is_a?(String)
        name = config.is_a?(Hash) ? config[kind] : nil
        name.to_s.strip.empty? ? "operator" : name
      end
      # ── the RepairSession doors (I06 operator-repair-session, Lane B) ────

      # Lane A's ONE dry-run boundary reader — PhaseRunner#preview_boundary
      # (the frozen cross-lane interface, Grounds ruling 8) — constructed over
      # the shared conn. The RepairSession end-and-resume door's audit and the
      # console panel's resumeability preview both compose THIS construction;
      # never a second one. The reader's own law: ZERO writes, ZERO publishes
      # (a dry-run that alerts would lie).
      # I70 `console-compose` D5: an ADDITIVE `state:` keyword — when the
      # caller already built the routing state (the console page's own
      # build), the panel's preview is derived from THAT state through the
      # SAME derivation boundary_read runs (no second State.build; the
      # panel's preview reads the CONSOLE's boundary — the ruled tiebreak).
      # nil (the default) is EXACTLY the landed path — the standalone doors
      # keep their own build.
      def repair_preview(conn, quest_id:, state: nil)
        Kquest::Orchestrator::PhaseRunner.new(conn: conn, supervisor: supervisor(conn))
                                         .preview_boundary(quest_id: quest_id,
                                                           event: "phase_complete",
                                                           state: state)
      end

      # The COMPOSED pause+open — the ACTIVE quest's repair open (Grounds
      # ruling 7): quests-row `for_update` FIRST; the ledgered active → paused
      # flip + its lifecycle row (the pause door's own inline shape — pause.rb
      # itself is untouched); then open_session! in the SAME transaction (the
      # launch gate's quests-row lock re-enters as a savepoint — same
      # connection). A live orchestrator holder (the in-flight attempt) is NOT
      # a refusal here: the pause is COMMITTED and {held: true} returned — the
      # action's flash teaches the re-open path (ruling 7: NOT a 422 — the
      # composed action did the thing it could). An already-open operator
      # session is reused (claimed); the pause still lands. Returns
      # {session:, held:}.
      def pause_and_open_repair_session!(conn, user:, quest:)
        held = false
        session = nil
        conn.transaction do
          locked = conn[:quests].where(id: quest.fetch(:id)).for_update.first
          unless locked && locked.fetch(:state) == "active"
            raise Kquest::Engine::Error,
                  "quest is not active (state #{locked ? locked.fetch(:state).inspect : 'absent'}) " \
                  "— the composed RepairSession open pauses an ACTIVE quest"
          end
          conn[:quests].where(id: quest.fetch(:id)).update(state: "paused")
          conn[:quest_lifecycle_events].insert(
            user_id: user.fetch(:id), quest_id: quest.fetch(:id),
            from_state: "active", to_state: "paused", actor: "operator",
            occurred_at: Time.now,
            note: "ui console RepairSession open door — composed pause for the repair " \
                  "path — operator #{user.fetch(:username)}"
          )
          begin
            session = open_session!(conn, user: user, quest: locked, purpose: "repair")
          rescue Kquest::Engine::Error => e
            # Only the write-guard refusal (the in-flight attempt holding the
            # gate) degrades to the held shape; anything else re-raises.
            raise unless e.error_class == "WriteGuard"

            held = true
          end
        end
        {session: session, held: held}
      end

      # The 2026-11-28 resume/restart law (the shakedown: SR-08's attempt
      # counts survived every door — 21/11 against a cap of 3 — and the
      # carried PROCESS_STOP markers taught each fresh session to refuse;
      # the operator's only path was stop → restart, which ALSO left the
      # counters): the operator resuming IS the decision to try again.
      # Reset the retry counters on every non-terminal phase and clear the
      # phases' ACTIVE stop directives (the `stop` key in phases.result —
      # the marker the phase contract carries into every prompt). The
      # audit history is untouched: quest_lifecycle_events keeps every
      # PROCESS_STOP ever recorded.
      def reset_phase_counters!(conn, quest_id)
        non_terminal = %w[pending running failed]
        conn[:phases].where(quest_id: quest_id, state: non_terminal)
                     .update(attempt_no: 1)
        conn[:phases].where(quest_id: quest_id)
                     .where(Sequel.lit("result ? 'stop'"))
                     .update(Sequel.lit("result = result - 'stop'"))
        nil
      end
    end
  end
end

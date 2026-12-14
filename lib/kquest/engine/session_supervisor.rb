# frozen_string_literal: true

require "json"
require "set"

module Kquest
  module Engine
    # Quest-scoped session lifecycle (I04 §5, R-043): the LAUNCH GATE (§5.3 —
    # transactional `SELECT … FOR UPDATE` on the quests row FIRST, then the
    # liveness check + the `sessions` insert; the refusal names the holder
    # session + driver, FM-16), the cold-boot protocol (L7 — reconstruct from
    # store-backed reads ONLY: `v_claim_closure`, `v_frontier_open`,
    # `v_unmined_sources`; no in-memory-only state), pause delivery (FM-19 —
    # at the turn boundary when the in-flight turn can complete, banked; else
    # `Chat#cancel`: CancelledError, no phantom terminal, the half-streamed
    # turn never appended, committed mutations survive), the REAPER (FM-21 —
    # orphaned `ended_at IS NULL` rows whose owner is gone get `ended_at`
    # stamped), and the ceiling menu record (FM-02/DR-06). Worker liveness
    # is a PORT (ENTRY 4's additive seam): the in-process session registry
    # remains the DEFAULT (every I13 behavior and test unchanged); a
    # registry-backed liveness source — the ENTRY 4 redis worker registry —
    # is constructor-injected (`liveness:`) and answers `session_live?` for
    # the gate, the reaper, and the banking paths. Orchestrator-vs-operator
    # launch modes write `sessions.driver` accordingly (L13 — identical
    # tools/constraints/audit).
    class SessionSupervisor
      # The port's default adapter: the IN-PROCESS registry of live session
      # ids (shared across supervisor instances — one process, one registry),
      # speaking the port protocol (`claim_session!` / `release_session!` /
      # `session_live?`). The redis worker registry answers the same protocol
      # (Kquest::Orchestrator::WorkerRegistry).
      class InProcessLiveness
        def initialize(set = SessionSupervisor.registry) = @set = set

        def claim_session!(session_id) = (@set << session_id)

        def release_session!(session_id) = (@set.delete(session_id))

        def session_live?(session_id) = @set.include?(session_id)
      end

      # The closed four-value vocabulary (`ck_sessions_purpose`), read here so
      # a caller learns the law at the gate rather than from a raw CHECK
      # violation (the `driver` check in #launch is the shape).
      PURPOSES = %w[phase briefing repair operator_write].freeze

      # Day-one liveness: the IN-PROCESS registry of live session ids — shared
      # across supervisor instances (one process, one registry); the ENTRY 4
      # worker-registry hosting is its successor via the `liveness:` port.
      def self.registry = @registry ||= Set.new

      def self.registry_clear = @registry = nil

      def live_sessions = self.class.registry

      def initialize(conn:, liveness: nil)
        @conn = conn
        @pause_requested = Set.new
        @liveness = liveness || InProcessLiveness.new
      end

      # ── the launch gate (FM-16 / E-1W) ─────────────────────────────────

      # The gate transaction takes the quests row FOR UPDATE FIRST (the row
      # lock serializes racing launches), then the liveness check + the
      # insert. Returns the new session id.
      #
      # `purpose:` is REQUIRED (I51 `briefing-pen`, note §2.10): the DOOR that
      # opens the session names the contract that serves it, so a door added
      # later cannot compile without saying what it is. The pairing CHECK
      # (`ck_sessions_purpose_driver`) makes the old status-keyed inference
      # unrepresentable in the row itself — an operator session can never read
      # `phase`, so `PhaseRunner` never has to guess one from `quests.state`.
      def launch(user_id:, quest_id:, phase_id:, mode:, driver:, model:, purpose:)
        raise Error, "driver #{driver.inspect} is not a launch mode (sessions.driver is " \
                     "'orchestrator' | 'operator' — L13: identical tools/constraints/audit)" \
          unless %w[orchestrator operator].include?(driver)
        unless PURPOSES.include?(purpose.to_s)
          raise Error, "purpose #{purpose.inspect} is not a contract (sessions.purpose is " \
                       "'phase' | 'briefing' | 'repair' | 'operator_write' — the door that " \
                       "opens the session names it)"
        end

        session_id = nil
        @conn.transaction do
          @conn[:quests].where(id: quest_id).for_update.first # the lock FIRST
          if (holder = live_holder(quest_id))
            raise Error.new(write_guard_refusal(quest_id: quest_id, session_id: holder[:id],
                                                driver: holder[:driver]), error_class: "WriteGuard")
          end
          session_id = @conn[:sessions].insert(
            user_id: user_id, quest_id: quest_id, phase_id: phase_id,
            mode: mode, driver: driver, model: model, purpose: purpose.to_s
          )
          @liveness.claim_session!(session_id)
        end
        session_id
      end

      # The lattice law of the 2026-11-29 guard-lock iteration, amended by
      # I08's write funnel: this is the exclusion lattice every writer path
      # answers to (the digs are
      # notes/incident-20261129T1130Z-graph-invalid-dual-arm.md, §The
      # deadlock dig, and
      # notes/incident-20261130T0215Z-allocation-lock-deadlock-ring.md — the
      # quests-row ring the OLD allocation bullet's law re-closed). THE TRUE LAW:
      # never hold a lock across anything that can wait on another transaction,
      # and no domain row is a mutex. The lattice:
      #
      #   · session creation → quests-row FOR UPDATE in the launch gate
      #     (`launch` takes the quests row FIRST, then checks + inserts) —
      #     the concurrent-launch window is closed by the quests-row lock,
      #     a verified fact (two racing launches serialize; exactly one
      #     wins — the frozen FM-16 test pins it), never a TODO;
      #   · steering → quests-row FOR UPDATE in the doors (pause/resume/
      #     stop/restart/archive and their console variants each gate on
      #     the quests row inside their own transactions);
      #   · allocation → the transaction-scope advisory funnel
      #     (`pg_advisory_xact_lock` keyed on the quest,
      #     `with_quest_allocation_lock` in tools.rb) — NEVER a quests-row
      #     lock: a row that is both data and lock is a lock FK checks,
      #     audit writes, and the database's own tuple-lock queue touch by
      #     accident, and the tuple-lock queue forces weak-mode accessors
      #     behind queued FOR UPDATE waiters regardless of app-level
      #     ordering — the FALSE "SAME root, taken first and alone ⇒ no
      #     deadlock" claim could not hold (both incidents). The funnel
      #     keeps the write tools' ALLOCATION+WRITE phases serialized
      #     (claims' quest_seq, the evidence E-ordinal, edge positions,
      #     report version_seq and the check-then-insert dedup guards —
      #     they raced across concurrent batch fibers), never around wire
      #     probes; it releases at the outer COMMIT or ROLLBACK, and a
      #     savepoint rollback inside the hold (the in-band refusal case)
      #     releases it early — the identical envelope the old quests-row
      #     row lock had, verified side by side on PostgreSQL 18.7
      #     (millisecond pure-DB holds);
      #   · session rows → detection needs no locks. `live_holder` is a
      #     PLAIN READ: it answers "is a live writer present?", it owns no
      #     mutual exclusion, so it takes no row locks and holds none until
      #     COMMIT. The old scan locked the sessions rows FOR UPDATE — that
      #     held the quest's open session row(s) until the CALLING transaction
      #     committed, mutexing every mutating tool call's entire work
      #     (the harness recheck runs inside the tool's savepoint) while
      #     other paths touched the same rows in a different order: the
      #     inconsistent lock order closed the observed 3–4-way deadlock
      #     ring (quest 99173bc4 round 4, three PG::TRDeadlockDetected
      #     audited as Sequel::SerializationFailure; the incident note's
      #     dig section has the full chain). Removing the lock removes the
      #     ordering divergence; detection semantics are unchanged — read
      #     committed open session rows for the quest, ask the liveness
      #     registry, return the first LIVE row (nil when none). The
      #     per-tool recheck granularity STAYS (defense in depth — the
      #     scan is lock-free and cheap).
      #
      # A live holder: an open session row whose owning worker is alive (the
      # liveness PORT answers — the in-process registry by default, the redis
      # worker registry when injected). A dead holder is not a violation —
      # the reaper owns that transition.
      def live_holder(quest_id)
        @conn[:sessions].where(quest_id: quest_id, ended_at: nil).each do |row|
          return row if @liveness.session_live?(row[:id])
        end
        nil
      end

      # The frozen `write-guard` text (harness.md) with placeholders
      # substituted — the launch refusal AND the harness's per-batch recheck
      # speak the same words.
      def write_guard_refusal(quest_id:, session_id:, driver:)
        ToolHarness::WRITE_GUARD_TEXT.gsub("<quest-id>", quest_id.to_s)
                                     .gsub("<session-id>", session_id.to_s)
                                     .gsub("<driver>", driver.to_s)
      end

      # The ToolHarness's defense-in-depth recheck: raises when a DIFFERENT
      # live writer holds the quest.
      def write_guard_for(session)
        quest_id = session.fetch(:quest_id)
        proc do
          holder = live_holder(quest_id)
          next if holder.nil? || holder[:id] == session.fetch(:id)

          raise Error.new(write_guard_refusal(quest_id: quest_id, session_id: holder[:id],
                                              driver: holder[:driver]), error_class: "WriteGuard")
        end
      end

      # ── the cold-boot protocol (L7) ────────────────────────────────────

      # Reconstruct from store-backed reads ONLY — the closure status, the
      # open frontier, the unmined sources. No in-memory-only state exists.
      def cold_boot(quest_id:)
        {
          claims: @conn["SELECT * FROM v_claim_closure WHERE quest_id = ?", quest_id].all,
          frontier: @conn["SELECT * FROM v_frontier_open WHERE quest_id = ?", quest_id].all,
          unmined_sources: @conn["SELECT * FROM v_unmined_sources WHERE quest_id = ?", quest_id].all
        }
      end

      # ── pause (FM-19 / E-PAUSE) ────────────────────────────────────────

      # An operator pause request: delivered at the NEXT TURN BOUNDARY (when
      # the in-flight turn can complete, banked) unless delivered mid-turn by
      # `cancel_now!`. Steering lands only through pause, never while
      # running (D5).
      def request_pause!(quest_id) = (@pause_requested << quest_id)

      def pause_requested?(quest_id) = @pause_requested.include?(quest_id)

      # Mid-turn delivery: `Chat#cancel` — CancelledError with NO phantom
      # terminal; the half-streamed turn is never appended; committed
      # mutations survive.
      def cancel_now!(chat) = chat.cancel

      # The boundary delivery: the ledgered `active → paused` transition
      # (quests.state + a quest_lifecycle_events row — I02's ledgered
      # transition) + the session banked.
      #
      # Idempotent on paused (2026-11-28): pause sources CONVERGE — the
      # engine's bank path and the boundary's unmatched-pause route both
      # deliver the same verdict, and the second arrival must be a no-op,
      # not a crash (the morning run died ugly on "not active (state
      # paused)" after the quest had already paused correctly).
      def pause_quest!(user_id:, quest_id:, actor: "operator", note: nil)
        @conn.transaction do
          quest = @conn[:quests].where(id: quest_id).for_update.first
          raise Error, "quest #{quest_id} is not active (state #{quest[:state].inspect}) — " \
                       "active → paused is a ledgered transition from active" if quest.nil? ||
                       (quest[:state] != "active" && quest[:state] != "paused")

          if quest[:state] == "paused"
            @pause_requested.delete(quest_id)
            next # already paused — the converging second pause is a no-op
          end

          @conn[:quests].where(id: quest_id).update(state: "paused")
          # I11 F2: the pause-clears-marker line — a paused quest is never
          # "awaiting inference"; the marker dies inside the ledgered
          # transition's transaction, never after it.
          @conn[:quests].where(id: quest_id).update(awaiting_inference_since: nil)
          @conn[:quest_lifecycle_events].insert(
            user_id: user_id, quest_id: quest_id,
            from_state: "active", to_state: "paused", actor: actor,
            occurred_at: Time.now, note: note
          )
        end
        @pause_requested.delete(quest_id)
        nil
      end

      # ── the standby marker (I11 F2) ──────────────────────────────────

      # `quests.awaiting_inference_since` — a nullable timestamptz MARKER,
      # never a lifecycle state (quests stay `active` while parked; the
      # launcher's one-worker-per-active-quest law reads `state` and is
      # untouched). SET only on the NULL→set transition — the burst's first
      # busy backoff; the boolean return is the transition the driver turns
      # into the one-per-burst `awaiting-inference` alert.
      def mark_awaiting_inference!(quest_id:)
        @conn[:quests].where(id: quest_id, awaiting_inference_since: nil)
                      .update(awaiting_inference_since: Time.now) == 1
      end

      # The marker nulled — the next successful step's seam and the ledgered
      # pause both land here (a paused quest is never awaiting inference;
      # the stale-marker lie is a defect).
      def clear_awaiting_inference!(quest_id:)
        @conn[:quests].where(id: quest_id).update(awaiting_inference_since: nil)
        nil
      end

      # ── the reaper (FM-21) ─────────────────────────────────────────────

      # Orphaned open sessions (ended_at IS NULL, owner gone — not in the
      # live registry) get ended_at stamped. After reaping, the launch gate
      # is open again — the cold-boot restart path.
      def reap_orphans!(quest_id: nil)
        reaped = []
        scope = @conn[:sessions].where(ended_at: nil)
        scope = scope.where(quest_id: quest_id) if quest_id
        scope.each do |row|
          next if @liveness.session_live?(row[:id])

          @conn[:sessions].where(id: row[:id]).update(ended_at: Time.now)
          reaped << row[:id]
        end
        reaped
      end

      # ── the ceiling menu record (FM-02 / DR-06) ────────────────────────

      # At the hard ceiling the session ends at the boundary and the durable
      # state names the two options — A swap-at-the-wall, B
      # compact-and-continue (the runtime operator decision; the interactive
      # surface over that state is ENTRY 5's).
      def end_at_ceiling!(session_id:, phase_id:, menu_record:)
        now = Time.now
        @conn[:phases].where(id: phase_id)
                      .update(result: Sequel.lit("coalesce(result, '{}'::jsonb) || ?::jsonb",
                                                 JSON.generate(ceiling: menu_record)))
        @conn[:sessions].where(id: session_id, ended_at: nil).update(ended_at: now)
        @liveness.release_session!(session_id)
        menu_record
      end

      # Bank the session (the boundary exit path): ended_at stamped, the
      # liveness registry released.
      def bank_session!(session_id:)
        @conn[:sessions].where(id: session_id, ended_at: nil).update(ended_at: Time.now)
        @liveness.release_session!(session_id)
        nil
      end
    end
  end
end

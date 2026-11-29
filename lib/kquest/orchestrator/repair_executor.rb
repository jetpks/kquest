# frozen_string_literal: true

require_relative "briefing_executor"
require_relative "repair_contract"
require_relative "phase_runner"

module Kquest
  module Orchestrator
    # The repair exchange executor (I06-RS A2): the AGENT half of an open
    # RepairSession — the operator's directed-repair path for a quest that
    # has left the rails (paused/stopped, the gate held by the operator's
    # session row). The GENERALIZED BriefingExecutor seam, built by
    # SUBCLASSING: the queue mechanics (`consume_next!`, the receipt law,
    # claim/release, the `after_turn` wiring) are inherited, never
    # duplicated; only the session SHAPE is overridden —
    #   surface  = the FULL registered surface (`PhaseRunner::OPERATOR_SURFACE`
    #              — graph tools + `source_read`/`source_grep` + web tools;
    #              the plan's pre-ruling: safe because every exchange is
    #              operator-turn-gated),
    #   contract = the RepairContract (the repair prompt law, the carried
    #              stop markers, the three-zero definitions),
    #   the binding-phase refusal wording names the repair door.
    # The briefing registration stays frozen — BriefingExecutor's default
    # path is byte-identical (the frozen briefing tests stay green
    # unamended).
    class RepairExecutor < BriefingExecutor
      def initialize(conn:, supervisor:, registry: nil, watcher: nil, publisher: nil,
                     after_turn: nil, contract_factory: nil, stderr: $stderr)
        super(conn: conn, supervisor: supervisor, registry: registry, watcher: watcher,
              publisher: publisher, after_turn: after_turn, stderr: stderr,
              # The contract default is decided HERE (the parent's `||=` would
              # keep its own briefing lambda): the RepairContract, unless the
              # caller injected a factory (the test-spy seam).
              contract_factory: contract_factory ||
                                 ->(args) { RepairContract.new(**args) },
              surface: Kquest::Orchestrator::PhaseRunner::OPERATOR_SURFACE)
      end

      # The binding-phase refusal names the REPAIR door (the session binds to
      # the quest's latest phase — or the round-one phase open_session! mints
      # on a phase-less quest; a missing row here is a broken session, and
      # the wording must send the operator to the right door).
      def missing_phase_refusal(tenancy)
        "the operator session #{tenancy.fetch(:id)} has no binding phase row — the " \
          "repair exchange cannot assemble (the RepairSession binds to the quest's " \
          "latest phase row; open the RepairSession through the repair door)"
      end
    end
  end
end

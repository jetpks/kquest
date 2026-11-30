# frozen_string_literal: true

require "set"

module Kquest
  module Engine
    # The in-process inference-busy registry (I11 G2): the Set of session ids
    # currently inside an inference-busy backoff burst — the class-registry
    # pattern of `SessionSupervisor.registry` (one process, one registry,
    # shared across every instance). The governor's busy arm marks a session
    # on entry to a busy backoff, the driver's `clear_inference_busy!` seam
    # clears it when the session progresses (or leaves the busy window), and
    # `SubagentRunner#run_child`'s suspending deadline timer consults it —
    # while a child's session waits behind the saturated inference thread,
    # its wall-clock deadline must not burn. No cross-process machinery: one
    # process hosts parent and children by the detached-task law.
    module InferenceBusy
      # The process-wide registry (lazily minted, the SessionSupervisor law).
      def self.registry = @registry ||= Set.new

      module_function

      def busy!(session_id) = registry << session_id

      def clear!(session_id) = registry.delete(session_id)

      def busy?(session_id) = registry.include?(session_id)
    end
  end
end

# frozen_string_literal: true

# The I11 inference-multiplex standby marker (lane busy-wait):
# `quests.awaiting_inference_since` — a NULLABLE timestamptz MARKER, never a
# lifecycle state. The quest STAYS `active` while parked behind a saturated
# inference thread (the launcher's one-worker-per-active-quest law,
# reboot-resume, and the repair-hold laws all read `state` and are untouched
# by construction); the marker is the derived standby signal the UI renders
# ("waiting for inference since X") and the observability surface reads.
# SET only on the burst's first busy backoff (the NULL→set transition),
# CLEARED on the next successful step and on a ledgered pause (a paused
# quest is never awaiting inference).
#
# House shape per `20261128000002_agenda_sources_are_citable.rb`: raw-SQL
# blocks, honest up AND down.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE quests
        ADD COLUMN awaiting_inference_since timestamp with time zone;
    SQL
  end

  down do
    run <<~'SQL'
      ALTER TABLE quests
        DROP COLUMN awaiting_inference_since;
    SQL
  end
end

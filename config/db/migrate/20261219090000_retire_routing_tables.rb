# frozen_string_literal: true

# I68 `router-cutover` (arc 5 ENTRY 2) — THE ROUTING TABLES ARE RETIRED. The routing law is
# `Kquest::Routing` (lib/kquest/routing/**): the transition table and its seed, the stop-rule
# table and its seed, the guard mini-language and the CHECK constraints that encoded the routing
# vocabularies are DELETED. After this migration a routing change is a Ruby change with a unit
# test — no migration, no seed, no ordinal shift. `ck_phases_kind` goes with them: the phase-kind
# vocabulary is `Kquest::Routing::Vocabulary::PHASE_KINDS`, held by a test over the stored rows
# (plan ruling 1 / superseded ruling 5).
ROM::SQL.migration do
  up do
    drop_table :stop_rules
    drop_table :phase_transitions
    ALTER = <<~SQL
      ALTER TABLE phases DROP CONSTRAINT IF EXISTS ck_phases_kind
    SQL
    run(ALTER)
  end

  # HONEST BY REFUSAL (I68 §D4): the retired law cannot be re-created as data by a down — the
  # rows would be a second copy of a law this revision no longer reads. To leave the cutover:
  # deploy the PREVIOUS revision's code together with ITS schema (revert this migration in the
  # same change as lib/kquest/routing/** and the runner), or restore the pre-cutover dump.
  down do
    raise "I68 router-cutover: the routing tables are retired and this migration does not " \
          "re-create them — the law is Kquest::Routing (lib/kquest/routing/**). Deploy the " \
          "previous revision's code with its own schema, or restore the pre-cutover dump " \
          "(notes/note-20261211T0144Z-dev-snapshot.md)."
  end
end

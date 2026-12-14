# frozen_string_literal: true

require_relative "../identity"

module Kquest
  module Identity
    # THE MIGRATION'S DATA PHASE (I52 `report-identity`; plan-20261127-v3-arc-2
    # ENTRY 3 §S3). Migration 40's three phases are DDL → THIS → DDL, and this
    # module is the middle one so the rewrite is replayable: a plain method over
    # a Sequel database, with no DDL of its own and no app boot (the migration
    # `require_relative`s it; the replay test drives it on a schema it restored
    # itself).
    #
    # WHAT IT DOES, and nothing else:
    #   * every `quests` row without a handle gets `Identity.seed_handle(:quest,
    #     <its uuid>)` — MINTED (SHA-256 through base58), never a substring,
    #     prefix or hex tail of the uuid it replaced (§AC5.3 pins the vector);
    #   * every `report_versions` row's uuid `id` becomes
    #     `Identity.seed_handle(:report, <that uuid string>)`, and its
    #     `report_citations` children are renamed FIRST so the rewrite never
    #     strands a citation — the composite FK is dropped by `DDL_BEFORE`, and
    #     children-first keeps the invariant true even if a run is interrupted.
    #
    # COLLISION RULE. Handles minted in this run are case-folded into one
    # `taken` set (APFS + Shrine are case-insensitive, so two case-different
    # handles are ONE path — §2.9's silent-overwrite class), and a collision
    # re-seeds with `"<seed>/<attempt>"` for attempt 1..ATTEMPTS. The seed is
    # namespaced by type inside `seed_handle`, so a quest and a report can never
    # collide even from the same uuid.
    #
    # IDEMPOTENT (§AC5.5). A row that already carries its type's handle SHAPE is
    # never re-minted: the second run of this method changes nothing — no
    # counter row, no re-derivation, no write. That is also what makes the
    # replay's "run it twice" arm meaningful rather than a tautology.
    #
    # NO BLOB IS MOVED, EVER (§G6 hazard 1). The pre-E3 objects under
    # `storage/store/reports/<uuid>/` keep their addresses; after this rewrite
    # the address is `reports/quest-<b58>/v00N-report-<b58>.md`, so a pre-E3
    # version's download finds no object and the door's existing missing-blob
    # class applies. Dev quests are scratch and the exported reports are the
    # record (the operator's standing ruling). A migration may not touch object
    # storage; moving the objects is a separate, out-of-fence job.
    module Backfill
      # The two shapes a row can already be in. A value that matches is a NAME
      # and is left alone; anything else (a uuid, a stray value) is re-minted.
      REPORT_SHAPE = /\Areport-[1-9A-HJ-NP-Za-km-z]{10}\z/
      QUEST_SHAPE = /\Aquest-[1-9A-HJ-NP-Za-km-z]{10}\z/

      module_function

      # `entropy:` is the optional handle source — a callable
      # `(type, seed) => handle` — so the replay test can FORCE a collision and
      # prove the retry. Nil means `Identity.seed_handle`: the migration's
      # deterministic arm, which is the only arm a migration may use.
      def run!(db, entropy: nil)
        mint = entropy || ->(type, seed) { Identity.seed_handle(type, seed) }
        backfill_quests!(db, mint)
        backfill_report_versions!(db, mint)
        db
      end

      def backfill_quests!(db, mint)
        taken = taken_handles(db[:quests].exclude(handle: nil).select_map(:handle))
        db[:quests].where(handle: nil).order(Sequel.asc(:id)).select_map(:id).each do |uuid|
          handle = unique_handle(mint, :quest, uuid.to_s, taken)
          db[:quests].where(id: uuid).update(handle: handle)
        end
      end

      def backfill_report_versions!(db, mint)
        taken = {}
        renames = db[:report_versions].order(Sequel.asc(:id)).select_map(:id).filter_map do |id|
          uuid = id.to_s
          next if uuid.match?(REPORT_SHAPE) # already a name — never re-minted

          [uuid, unique_handle(mint, :report, uuid, taken)]
        end
        return if renames.empty?

        renames.each do |uuid, handle|
          db[:report_citations].where(report_version_id: uuid).update(report_version_id: handle)
          db[:report_versions].where(id: uuid).update(id: handle)
        end
      end

      # The first candidate is the row's own derivation; the retries re-seed
      # WITH the attempt, so a collision is a different handle rather than the
      # same refused one. Bounded at ATTEMPTS retries, then loud.
      def unique_handle(mint, type, seed, taken)
        (0..Identity::ATTEMPTS).each do |attempt|
          handle = mint.call(type, attempt.zero? ? seed : "#{seed}/#{attempt}")
          key = handle.to_s.downcase
          next if taken[key]

          taken[key] = true
          return handle
        end
        raise Kquest::Engine::Error,
              "identity backfill: #{Identity::ATTEMPTS + 1} attempts could not mint a free #{type} " \
              "handle for seed #{seed.inspect} — every candidate collided with a handle already " \
              "minted in this run (#{taken.size} taken). The collision rule is not converging; " \
              "refusing rather than writing a duplicate"
      end

      def taken_handles(handles)
        handles.each_with_object({}) { |handle, seen| seen[handle.to_s.downcase] = true }
      end
    end
  end
end

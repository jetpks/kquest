# frozen_string_literal: true

# The ENTRY-1 coordinate flip (chunk-substrate): the chunk coordinate system
# moves from CHARACTER offsets to UTF-8 BYTE offsets into the stored snapshot
# — `chunks.char_start/char_end/snapshot_char_count` die,
# `byte_start/byte_end/snapshot_byte_count` land with the SAME constraint
# names byte-denominated, and `sources` gains `snapshot_byte_count` alongside
# the SURVIVING `snapshot_char_count` (the evidence-leg FKs pin the char
# column until ENTRY 2 flips them). `chunk_strategies.target_chars/
# overlap_chars` rename to `target_bytes/overlap_bytes` (value 800 stays, now
# bytes — supervisor ruling 3).
#
# Two chunk-space laws bind here:
#   - chunks are a REBUILDABLE INDEX (the plan's index/record separation):
#     the migration RAISES LOUDLY if any chunks rows exist at run time —
#     re-chunking regenerates them from the snapshot + strategy row (the
#     re-chunk backfill was ruled moot on the wiped dev DB). No existing-data
#     considerations, ever.
#   - snapshot immutability: the bytes a chunk row addresses are the
#     canonical scrubbed read of the stored blob (Kquest::Pipeline::
#     ReadSnapshot semantics — the uploader location read, retag, scrub).
#
# House shape per `20261128000002_agenda_sources_are_citable.rb`: raw-SQL
# blocks, FK-ordered drops, honest best-effort down.
Sequel.migration do
  up do
    # The rebuildable-index guard: chunks rows at migration time mean a stale
    # generation the re-chunk job must regenerate — never silently dropped.
    run <<~'SQL'
      DO $$
      BEGIN
        IF EXISTS (SELECT 1 FROM chunks) THEN
          RAISE EXCEPTION 'migration 20261129150000: chunks rows exist — chunks are a rebuildable index; re-chunk (delete the strategy''s chunk rows and re-run the chunk job) before flipping to byte coordinates';
        END IF;
      END $$;
    SQL

    # ── sources: the byte count joins the char count (which SURVIVES — the
    # evidence/conflict/report FKs still pin `uq_sources_id_user_chars`
    # until ENTRY 2). Added nullable, backfilled from the stored snapshot
    # blob through the canonical read, then constrained.
    run <<~SQL
      ALTER TABLE sources ADD COLUMN snapshot_byte_count integer;
    SQL

    # The backfill cannot be SQL: the snapshot bytes live OUTSIDE the
    # database (the Shrine blob store — filesystem in dev, memory in test),
    # so no SQL expression can derive the count. Each stored snapshot is
    # read through the canonical read (Kquest::Pipeline::ReadSnapshot: the
    # uploader location read, binary-retag, scrub) and the scrubbed text's
    # bytesize recorded — the same bytes the chunker and the serve receipts
    # address. A missing blob raises loudly (the uploader's FileNotFound) —
    # never a lying default. A no-op on the empty post-wipe dev/test DBs.
    self[:sources].order(:id).select(:id, :user_id, :urn).each do |source|
      snapshot = Kquest::Pipeline::ReadSnapshot.call(user_id: source[:user_id],
                                                     source_urn: source[:urn])
      self[:sources].where(id: source[:id]).update(snapshot_byte_count: snapshot.bytesize)
    end

    run <<~'SQL'
      ALTER TABLE sources
        ALTER COLUMN snapshot_byte_count SET NOT NULL,
        ADD CONSTRAINT ck_sources_snapshot_bytes CHECK (snapshot_byte_count > 0),
        ADD CONSTRAINT uq_sources_id_user_bytes UNIQUE (id, user_id, snapshot_byte_count);
    SQL

    # ── chunks: the FK-ordered flip (the 20261128 amendment's pattern — the
    # old composite FK dies first, then the char columns and their table
    # CHECKs, then the byte columns with the SAME constraint names
    # byte-denominated, then the replacement composite FK pinning the chunk's
    # byte count to its source's). The column-level CHECKs (ck_chunks_start,
    # ck_chunks_snapshot_bytes) drop with their columns; the new columns
    # re-pin them. `uq_chunks_source_strategy_ordinal`, `search_tsv`, and
    # `idx_chunks_strategy` are coordinate-agnostic and survive untouched.
    run <<~'SQL'
      ALTER TABLE chunks DROP CONSTRAINT fk_chunks_source;

      ALTER TABLE chunks
        DROP CONSTRAINT ck_chunks_offsets,
        DROP CONSTRAINT ck_chunks_span_bounded,
        DROP CONSTRAINT ck_chunks_len_coherent,
        DROP COLUMN char_start,
        DROP COLUMN char_end,
        DROP COLUMN snapshot_char_count;

      ALTER TABLE chunks
        ADD COLUMN byte_start integer NOT NULL
          CONSTRAINT ck_chunks_start CHECK (byte_start >= 0),
        ADD COLUMN byte_end integer NOT NULL,
        ADD COLUMN snapshot_byte_count integer NOT NULL
          CONSTRAINT ck_chunks_snapshot_bytes CHECK (snapshot_byte_count > 0);

      ALTER TABLE chunks
        ADD CONSTRAINT ck_chunks_offsets CHECK (byte_end > byte_start),
        ADD CONSTRAINT ck_chunks_span_bounded CHECK (byte_end <= snapshot_byte_count),
        ADD CONSTRAINT ck_chunks_len_coherent CHECK (octet_length(text) = byte_end - byte_start);

      ALTER TABLE chunks ADD CONSTRAINT fk_chunks_source
        FOREIGN KEY (source_id, user_id, snapshot_byte_count)
        REFERENCES sources (id, user_id, snapshot_byte_count);
    SQL

    # ── chunk_strategies: the parameter columns rename; the CHECK names
    # (ck_chunk_strategies_target / ck_chunk_strategies_overlap /
    # ck_chunk_strategies_overlap_lt_target) survive attached to the renamed
    # columns with byte semantics.
    run <<~'SQL'
      ALTER TABLE chunk_strategies RENAME COLUMN target_chars TO target_bytes;
      ALTER TABLE chunk_strategies RENAME COLUMN overlap_chars TO overlap_bytes;
      -- the auto-NOT-NULL constraint names survive a column rename as data:
      -- rename them too, so no "_chars" name ever means bytes (the standing
      -- _chars-means-bytes trap).
      ALTER TABLE chunk_strategies
        RENAME CONSTRAINT chunk_strategies_target_chars_not_null TO chunk_strategies_target_bytes_not_null;
      ALTER TABLE chunk_strategies
        RENAME CONSTRAINT chunk_strategies_overlap_chars_not_null TO chunk_strategies_overlap_bytes_not_null;
    SQL
  end

  down do
    # Honest best-effort reversal: chunk byte coordinates cannot be recomputed
    # into char offsets without re-chunking (chunks are a rebuildable index —
    # the char columns return nullable and the byte rows die with their
    # columns; a re-chunk on the char chunker repopulates them).
    run <<~'SQL'
      ALTER TABLE chunks DROP CONSTRAINT fk_chunks_source;

      ALTER TABLE chunks
        DROP CONSTRAINT ck_chunks_offsets,
        DROP CONSTRAINT ck_chunks_span_bounded,
        DROP CONSTRAINT ck_chunks_len_coherent,
        DROP COLUMN byte_start,
        DROP COLUMN byte_end,
        DROP COLUMN snapshot_byte_count;

      ALTER TABLE chunks
        ADD COLUMN char_start integer,
        ADD COLUMN char_end integer,
        ADD COLUMN snapshot_char_count integer;

      ALTER TABLE chunks
        ADD CONSTRAINT ck_chunks_offsets CHECK (char_end > char_start),
        ADD CONSTRAINT ck_chunks_span_bounded CHECK (char_end <= snapshot_char_count),
        ADD CONSTRAINT ck_chunks_len_coherent CHECK (char_length(text) = char_end - char_start);

      ALTER TABLE chunk_strategies RENAME COLUMN target_bytes TO target_chars;
      ALTER TABLE chunk_strategies RENAME COLUMN overlap_bytes TO overlap_chars;
      ALTER TABLE chunk_strategies
        RENAME CONSTRAINT chunk_strategies_target_bytes_not_null TO chunk_strategies_target_chars_not_null;
      ALTER TABLE chunk_strategies
        RENAME CONSTRAINT chunk_strategies_overlap_bytes_not_null TO chunk_strategies_overlap_chars_not_null;

      ALTER TABLE sources
        DROP CONSTRAINT uq_sources_id_user_bytes,
        DROP CONSTRAINT ck_sources_snapshot_bytes,
        ALTER COLUMN snapshot_byte_count DROP NOT NULL,
        DROP COLUMN snapshot_byte_count;
    SQL
  end
end

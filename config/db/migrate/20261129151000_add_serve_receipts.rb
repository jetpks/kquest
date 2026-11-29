# frozen_string_literal: true

# The serve-receipt substrate (chunk-substrate): the RECORD side of the
# plan's index/record separation — byte ranges actually SERVED to a quest's
# session, appended by the serving tools (source_read / source_grep /
# retrieve) inside their own savepoint. Byte ranges, never chunk ids: chunk
# regeneration must not invalidate them. Nothing reads them yet (ENTRY 2's
# read-receipt containment guard) — the substrate lands first.
#
# Scoping: quest-scoped to the SESSION's quest (never `retrieve`'s optional
# `quest` search parameter), session-stamped, tenancy-pinned through the
# existing composite-FK targets (`uq_quests_id_user`, `uq_sources_id_user`,
# `uq_sessions_id_quest`). The id/user unique pairs are the composite-FK
# target pattern every tenanted table carries.
#
# House shape per the 20261128000002 amendment: raw-SQL heredoc, honest
# best-effort down.
Sequel.migration do
  up do
    run <<~'SQL'
      CREATE TABLE serve_receipts (
        id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        user_id     uuid NOT NULL,
        quest_id    uuid NOT NULL,
        session_id  uuid NOT NULL,
        source_id   uuid NOT NULL,
        byte_start  integer NOT NULL CONSTRAINT ck_serve_receipts_start CHECK (byte_start >= 0),
        byte_end    integer NOT NULL,
        created_at  timestamptz NOT NULL DEFAULT now(),
        CONSTRAINT ck_serve_receipts_offsets CHECK (byte_end > byte_start),
        CONSTRAINT uq_serve_receipts_id_user UNIQUE (id, user_id),
        CONSTRAINT uq_serve_receipts_id_quest UNIQUE (id, quest_id),
        CONSTRAINT fk_serve_receipts_quest
          FOREIGN KEY (quest_id, user_id) REFERENCES quests (id, user_id),
        CONSTRAINT fk_serve_receipts_source
          FOREIGN KEY (source_id, user_id) REFERENCES sources (id, user_id),
        CONSTRAINT fk_serve_receipts_session
          FOREIGN KEY (session_id, quest_id) REFERENCES sessions (id, quest_id)
      );

      -- the containment index (ENTRY 2's guard reads it: a cited range maps
      -- onto the union of ranges served to the quest)
      CREATE INDEX idx_serve_receipts_containment
        ON serve_receipts (quest_id, source_id, byte_start, byte_end);
      CREATE INDEX idx_serve_receipts_session ON serve_receipts (session_id);
    SQL
  end

  down do
    run <<~'SQL'
      DROP TABLE serve_receipts;
    SQL
  end
end

# frozen_string_literal: true

# Stage 1 step (4), re-shaped by the operator's ruling of 2026-12-02: *"this is
# exactly the kind of work i would expect an llm to be good at and delegate to
# it."* Triage — filing open questions beside chapters — is a judgment the
# MODEL proposes and the operator reviews; nobody performs 56 clicks.
#
# Provenance for the adjacency set in step (3): WHO set `chapter_id` and WHY.
#   chapter_set_by  — 'model' (the adjacency proposer) | 'operator' (the
#                     file-beside door). NULL when no chapter is set.
#   chapter_reason  — the proposer's one-line rule for the filing ("the
#                     chapter's answer hinges on this gap"); cleared when the
#                     operator overrides, since the override IS the reason.
# The page renders the reason under the chapter so review is a glance.
#
# Nullable columns; nothing in the orchestrator reads them. House shape.
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE frontier_entries
        ADD COLUMN chapter_set_by text,
        ADD COLUMN chapter_reason text,
        ADD CONSTRAINT ck_frontier_entries_chapter_set_by
          CHECK ((chapter_set_by IS NULL) OR (chapter_set_by = ANY (ARRAY['model'::text, 'operator'::text]))),
        ADD CONSTRAINT ck_frontier_entries_chapter_provenance
          CHECK (((chapter_id IS NULL) AND (chapter_set_by IS NULL)) OR ((chapter_id IS NOT NULL) AND (chapter_set_by IS NOT NULL)));
    SQL
  end

  down do
    run <<~'SQL'
      ALTER TABLE frontier_entries
        DROP CONSTRAINT ck_frontier_entries_chapter_provenance,
        DROP CONSTRAINT ck_frontier_entries_chapter_set_by,
        DROP COLUMN chapter_reason,
        DROP COLUMN chapter_set_by;
    SQL
  end
end

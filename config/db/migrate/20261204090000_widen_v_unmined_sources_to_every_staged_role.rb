# frozen_string_literal: true

# v_unmined_sources: every staged source counts, whatever its provenance role.
#
# The view predates the R-003 amendment (2026-11-28 — `agenda_stage.rb`'s
# header: a briefing-staged source is role `agenda` as PROVENANCE, "readable
# direction AND a citable corpus member like any fetched source… role is
# provenance, never a citation permission"). The decompose task text teaches
# the amendment ("Already-staged sources (ANY role) are citable NOW… The
# agenda documents are likely your best primaries"), but the gate's counter
# kept the pre-amendment filter `s.role = 'citable'` — so a quest whose whole
# staged corpus came in through the briefing read `decompose_remaining = 0`
# with most of that corpus unmined. The counter is the decompose gate's own
# input (v_decompose_remaining → the legacy `decompose → decompose` repeat
# row); blind, it could not have caught an unconditional hand-off even if the
# hand-off had consulted it.
#
# Observed live (quest b43fa9be, 2026-12-04 — the second fresh quest on the
# stage-2 machine, `notes/note-20261204T0855Z-crypto-quest-premature-synthesis-
# diagnosis.md` §3.3): 27 agenda sources staged, 15 with no evidence at
# decompose's exit (the quantum primaries, the Bernstein corpus, FIPS 203 —
# three of six chapters' worth), `decompose_remaining=0` on every STATUS
# line. I01 DR-29.
#
# down: honest — restores the pre-amendment filter (agenda sources leave the
# count again). `v_decompose_remaining` reads this view unchanged.
Sequel.migration do
  up do
    run <<~'SQL'
      CREATE OR REPLACE VIEW v_unmined_sources AS
      SELECT qs.quest_id,
             qs.source_id,
             s.urn,
             s.title
      FROM quest_sources qs
      JOIN sources s ON s.id = qs.source_id AND s.user_id = qs.user_id
      WHERE s.role IN ('citable', 'agenda')
        AND NOT EXISTS (
          SELECT 1 FROM evidence e
          WHERE e.source_id = qs.source_id AND e.quest_id = qs.quest_id
        );
    SQL
  end

  down do
    run <<~'SQL'
      CREATE OR REPLACE VIEW v_unmined_sources AS
      SELECT qs.quest_id,
             qs.source_id,
             s.urn,
             s.title
      FROM quest_sources qs
      JOIN sources s ON s.id = qs.source_id AND s.user_id = qs.user_id
      WHERE s.role = 'citable'
        AND NOT EXISTS (
          SELECT 1 FROM evidence e
          WHERE e.source_id = qs.source_id AND e.quest_id = qs.quest_id
        );
    SQL
  end
end

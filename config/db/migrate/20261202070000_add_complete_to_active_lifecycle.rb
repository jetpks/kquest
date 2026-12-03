# frozen_string_literal: true

# The re-open law amendment (quest restructure stage 2, I-0 `reopen`; I02
# DR-18; operator ruling 2026-12-02, verbatim: "complete -> active should be a
# logged law amendment. the system should support the work, not bind it, and
# an operator wanting to move a quest from complete to active is valid.").
# `ck_quest_lifecycle_transition` gains its tenth pair ('complete', 'active'):
# a completed quest re-opens through the ledgered door (POST
# /quests/:quest_id/reopen — the lifecycle row, quests.state, and a minted
# pending phase in ONE transaction), never through a bare column flip. The
# design side moves in the same change (design/I02-cross-quest/artifacts/
# schema-i02.sql carries the same ten pairs in the same order, so the fidelity
# digest's deparse matches on both sides). The archive gates are UNTOUCHED
# (ck_quest_lifecycle_archive_pair, ck_quest_lifecycle_archive_counts_pair,
# ck_quest_lifecycle_archive_fingerprint_pair, uq_quest_lifecycle_archive_once):
# a re-open row carries no verification phase, no archive counts and no
# fingerprint (to_state is not 'archived'). Raw-SQL blocks, honest up AND down
# (the I11/I12 house shape). DOWN re-adds the nine-pair list of
# 20261124000003_add_cross_quest_i02 and deletes NOTHING: on a database that
# already carries complete -> active rows the down FAILS loudly on the CHECK
# (an audit ledger is never pruned by a rollback — the operator disposes).
Sequel.migration do
  up do
    run <<~'SQL'
      ALTER TABLE quest_lifecycle_events DROP CONSTRAINT ck_quest_lifecycle_transition;
      ALTER TABLE quest_lifecycle_events
        ADD CONSTRAINT ck_quest_lifecycle_transition CHECK ((from_state, to_state) IN (
            ('active',  'paused'),
            ('paused',  'active'),
            ('active',  'complete'),
            ('paused',  'complete'),
            ('active',  'stopped'),
            ('paused',  'stopped'),
            ('stopped', 'active'),
            ('complete','active'),
            ('complete','archived'),
            ('stopped', 'archived')));
    SQL
  end

  down do
    run <<~'SQL'
      ALTER TABLE quest_lifecycle_events DROP CONSTRAINT ck_quest_lifecycle_transition;
      ALTER TABLE quest_lifecycle_events
        ADD CONSTRAINT ck_quest_lifecycle_transition CHECK ((from_state, to_state) IN (
            ('active',  'paused'),
            ('paused',  'active'),
            ('active',  'complete'),
            ('paused',  'complete'),
            ('active',  'stopped'),
            ('paused',  'stopped'),
            ('stopped', 'active'),
            ('complete','archived'),
            ('stopped', 'archived')));
    SQL
  end
end

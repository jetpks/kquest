# frozen_string_literal: true

# THE FROZEN RECORD (I68 `router-cutover` step 1, AC2) — the 60 named examples' expected
# `(rule, target, exit)` AS THE LANDED READER ANSWERED THEM, extracted at the PRE tip
# through the landed `PhaseRunner#boundary_read(…, values:)` over the seeded transition
# table (probes/extract_examples_record.rb; the row-93 raise class read through the row's
# ADOPTED intended route, I68-R1). `-` = the landed reader matched NO row (the loud
# fallback / the briefing await). `examples_test` replays this record against `decide`.
EXAMPLES_RECORD = [
  EXAMPLE the-cap-crossing-shadows-rule-0 cap-route synthesis route-to-synthesis
  EXAMPLE the-cap-crossing-shadows-the-return-row - - -
  EXAMPLE the-cap-crossing-routes-with-the-detour-carrier cap-route synthesis route-to-synthesis
  EXAMPLE repeat@settle repeat@settle settle settle-repeat
  EXAMPLE repeat@corroborate repeat@corroborate corroborate corroborate-repeat
  EXAMPLE theta-handoff.depth@settle theta-handoff.depth@settle corroborate theta-band-handoff
  EXAMPLE theta-handoff.breadth@settle theta-handoff.breadth@settle explore theta-band-handoff
  EXAMPLE theta-handoff.balanced@corroborate theta-handoff.balanced@corroborate settle theta-band-handoff
  EXAMPLE map-promote@settle map-promote@settle survey map-promote
  EXAMPLE build-return@settle build-return@settle decompose counter-exit
  EXAMPLE staged-wait@settle staged-wait@settle paused staged-wait
  EXAMPLE decompose.staged-wait decompose.staged-wait paused staged-wait
  EXAMPLE queue-drained-exit@settle queue-drained-exit@settle synthesis queue-drained-exit
  EXAMPLE map-empty-exit@settle map-empty-exit@settle synthesis map-empty-exit
  EXAMPLE map-empty-exit@survey map-empty-exit@survey synthesis map-empty-exit
  EXAMPLE queue-drained-exit@decompose decompose.queue-drained-exit synthesis queue-drained-exit
  EXAMPLE build-loop.unmined build-loop.unmined decompose counter-exit
  EXAMPLE owed-band.settle owed-band.settle settle autonomy-handoff
  EXAMPLE the-promote-shadows-the-build-gate-under-churn decompose.map-promote survey map-promote
  EXAMPLE synthesis-with-a-draftable-section-but-no-row - - -
  EXAMPLE section-loop-return-refires section-loop-return synthesis section-loop
  EXAMPLE section-recheck-enters-verification section-recheck verification section-review-recheck
  EXAMPLE section-revise-reenter section-revise-reenter synthesis section-revise-reenter
  EXAMPLE section-enter section-enter verification section-review-enter
  EXAMPLE chapter-assemble chapter-assemble verification chapter-assemble
  EXAMPLE report-assemble report-assemble verification report-assemble
  EXAMPLE section-rearm section-rearm verification section-review-rearm
  EXAMPLE section-escalate section-escalate paused section-escalate
  EXAMPLE section-revise section-revise synthesis section-revise
  EXAMPLE section-return section-return verification section-review-return
  EXAMPLE chapter-next chapter-next verification chapter-next
  EXAMPLE level-escalate level-escalate paused level-escalate
  EXAMPLE level-redraft level-redraft synthesis level-redraft
  EXAMPLE report-bind report-bind synthesis report-bind
  EXAMPLE citation-coverage-exit citation-coverage-exit verification citation-coverage-exit
  EXAMPLE verification-terminal verification-terminal quest-done verification-terminal
  EXAMPLE mass-decay-primary mass-decay-primary synthesis mass-decay-primary
  EXAMPLE drain-entry drain-entry descent-drain drain-entry
  EXAMPLE drain-plateau-cut drain-plateau-cut synthesis plateau-cut-backstop
  EXAMPLE drained-exit@descent-drain drained-exit@descent-drain synthesis drained-exit
  EXAMPLE budget-pause@briefing-init budget-pause@briefing-init paused pause-and-present
  EXAMPLE budget-pause@decompose-under-scope-complete budget-pause@decompose paused pause-and-present
  EXAMPLE budget-routes-to-synthesis-under-churn route-to-synthesis@any-work-phase synthesis route-to-synthesis
  EXAMPLE budget-bind-route budget-bind-route synthesis route-to-synthesis
  EXAMPLE budget-pause@any-finisher-phase budget-pause@any-finisher-phase paused pause-and-present
  EXAMPLE budget-off-never-fires - - -
  EXAMPLE cap-pause cap-pause paused pause-and-present
  EXAMPLE cap-checkpoint-pause@explore-through-the-sweep cap-checkpoint-pause@explore paused pause-and-present
  EXAMPLE cap-route cap-route synthesis route-to-synthesis
  EXAMPLE transcript-ceiling-pause transcript-ceiling-pause paused pause-and-present
  EXAMPLE slow-stall-pause slow-stall-pause paused pause-and-present
  EXAMPLE retry-cap-pause retry-cap-pause paused pause-and-present
  EXAMPLE graph-remediate graph-remediate remediate graph-remediate
  EXAMPLE stop-loud stop-loud stopped stop-loud
  EXAMPLE remediated-return.decompose remediated-return.decompose decompose remediated-return
  EXAMPLE remediate-falls-through-to-the-loud-pause - - -
  EXAMPLE entry-handoff.balanced entry-handoff.balanced settle autonomy-handoff
  EXAMPLE briefing-init-awaits-without-a-row - - -
  EXAMPLE rework-pause-is-unresolvable-in-the-landed-evaluator - - -
  EXAMPLE unmatched-pause-at-a-work-phase - - -
].freeze

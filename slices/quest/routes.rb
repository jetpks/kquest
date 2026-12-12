# frozen_string_literal: true

module Quest
  # The quest slice's routes (I16 Part 1 + Part 8): the quest VIEW and the
  # lifecycle door (pause is the ONLY door while running — D5), plus the cost
  # views (the spend ledger's reading surfaces; the live tail is served by the
  # watch slice). The I15 frozen URL contract (`/quests/:quest_id/stream`)
  # belongs to the watch slice's own routes — untouched here.
  #
  # The I17 additions (additive — the landed lines above stay byte-identical):
  # the steering console (the GET page + the FIVE ledgered steering doors —
  # resume/stop/restart/mute/session-end; I17 Parts 1, 2, 6) and the
  # interactive briefing (the GET page + the session door + the sign-off
  # door; I17 Part 3). The I18 chat (the §8 amendment): ONE chat surface —
  # the staging forms are GONE and the operator turn rides the turns door
  # (enqueue only — the worker executes; zero-auto is absolute). Every write
  # is owner-gated through the ONE OperatorWrite door.
  class Routes < Hanami::Routes
    get  "/quests/:quest_id",           to: "quest_show"
    post "/quests/:quest_id/pause",     to: "pause"
    post "/quests/:quest_id/resume",    to: "resume"
    post "/quests/:quest_id/archive",   to: "archive"
    post "/quests/:quest_id/reopen",    to: "console_reopen"
    get  "/quests/:quest_id/costs",     to: "costs_index"
    get  "/quests/:quest_id/costs.csv", to: "costs_export"

    get  "/quests/:quest_id/console",              to: "console_index"
    # The agent pane's polling door (thinking + tool calls; JSON).
    get  "/quests/:quest_id/console/agent-log",    to: "console_agent_log"
    post "/quests/:quest_id/console/resume",       to: "console_resume"
    post "/quests/:quest_id/console/stop",         to: "console_stop"
    post "/quests/:quest_id/console/restart",      to: "console_restart"
    post "/quests/:quest_id/console/mute",         to: "console_mute"
    post "/quests/:quest_id/console/session/end",  to: "console_session_end"

    # The I06 RepairSession doors (additive — the landed lines above stay
    # byte-identical): the composed open (paused/stopped → open directly;
    # active → ONE composed pause+open), the audit-guarded end-and-resume,
    # the JSON resumeability preview, and the operator-turn enqueue door.
    post "/quests/:quest_id/console/repair-session", to: "console_repair_session_open"
    post "/quests/:quest_id/console/repair-session/end-and-resume",
         to: "console_repair_session_end_and_resume"
    get  "/quests/:quest_id/console/repair-session/preview",
         to: "console_repair_session_preview"
    post "/quests/:quest_id/console/repair-session/turns", to: "console_repair_session_turn"

    get  "/quests/:quest_id/briefing",             to: "briefing_index"
    # ONE staged agenda source's snapshot (the expand-under rows' lazy
    # fetch — JSON, not a page; the briefing stays the operator's context).
    get  "/quests/:quest_id/briefing/agenda/:source_id", to: "briefing_agenda_source"
    post "/quests/:quest_id/briefing/session",     to: "briefing_session"
    post "/quests/:quest_id/briefing/turns",       to: "briefing_turn"
    # I51 `briefing-pen`: the briefing's TERMINUS (the one door that accepts the
    # skeleton and releases the pen) and the pen's three verbs, each a thin door
    # onto the audited funnel (`OperatorWrite.write!`) — one door per write, no
    # page-side mutation (note §2.6, Spec §S3.3/§S3.6).
    post "/quests/:quest_id/briefing/finalize",    to: "briefing_finalize"
    post "/quests/:quest_id/briefing/propose",     to: "briefing_propose"
    post "/quests/:quest_id/briefing/dispose",     to: "briefing_dispose"
    post "/quests/:quest_id/briefing/edit",        to: "briefing_edit"
    # I59 `rivals` §S1.7: the console's PROPOSALS disposal door — the
    # carve-out's audited arm (`dispose_staged!`), lawful while an
    # orchestrator session is live; every other operator write keeps both
    # gates through `write!`.
    post "/quests/:quest_id/console/proposals/dispose", to: "console_proposal_dispose"
  end
end

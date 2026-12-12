## harness

The ToolHarness dispatch contract (I04 §2.4): wraps every registered
tool with same-transaction audit, per-call deadline, result caps, budget
guards, and profile restriction. Five harness-level frozen texts:
unknown-tool (FM-12), the write-guard (FM-16), the turn guard (I58
`pen-turn-and-fold` — the operator writes only on their turn), the tool
deadline (FM-04), tool failure (the I15 never-raw backstop — BACKLOG H0).

### canonical

```json
{"tool": "<any registered tool>", "…": "the tool's own canonical call"}
```

### refusal: unknown-tool

```
REFUSAL: no such tool: <name> — this session's legal tools: <legal-tools>; call one of those (the tool name IS the operation; there is no op key)
```

EVIDENCE: /Users/eric/architect/spaces/20261122-kquest/repos/fast-llm/gems/completions/docs/reference/tools.md §no such tool

### refusal: write-guard

```
REFUSAL: WRITE-GUARD: quest <quest-id> is held by live writer session <session-id> (driver <driver>) — pause-and-resume to take over; this session may not mutate (one active writer per quest)
```

EVIDENCE: design/I04-agent-loop/artifacts/failure-modes.tsv §FM-16

### refusal: turn-guard

```
REFUSAL: TURN-GUARD: the agent holds the pen — %{why}; wait for its reply and write then (the pen is yours only on your turn: BRIEF §6 L20)
```

EVIDENCE: architecture/BRIEF.md §6 L20, L15 (I58 `pen-turn-and-fold` ENTRY 2 — the pen is enabled only on the operator's turn)

### refusal: tool-deadline

```
REFUSAL: TOOL-DEADLINE: <tool> exceeded tool_timeout_s (elapsed 120s; ran: source_grep pattern=… src=C13) — narrow the request (smaller range, narrower pattern, fewer rows) and retry; the session is alive and routes around it
```

EVIDENCE: design/I04-agent-loop/artifacts/failure-modes.tsv §FM-04

### refusal: tool-failure

```
REFUSAL: TOOL-FAILURE: %{tool} failed inside the tool (%{class}) — an internal failure, not your arguments: retry the call once, then %{route}
```

EVIDENCE: /Users/eric/architect/spaces/20261127-pretty-website/architecture/BACKLOG.md §A H0 (the 2026-11-30 operator ruling — the never-raw law made true by construction: the model never sees raw exception text, every frozen failure line names the tool, says the failure is internal, and gives a concrete next step; the raw class stays in the audit and the raw message with its backtrace in the operator log)

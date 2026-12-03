import { useState } from 'react'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert'

// THE MODE SELECT (quest restructure stage 2, I21 `explore-survey`; I01
// DR-26) — the create-quest form's `mode` field: the question the quest
// asks. The mode is read exactly once, at the briefing hand-off, to choose
// the work kind the runner enters (report → settle, depth → corroborate,
// breadth → explore, library → survey); switching it later is pause → set →
// resume (stage 3), never a control here.
//
// The vendored Select (never a hand-rolled control) rides the NATIVE form
// the way the Frontier page's file-beside select does (the stage-1 pattern):
// the Radix select is controlled by React state and a hidden `name="mode"`
// input carries the chosen value to the POST — the form posts what the
// operator chose (the server validates the value against the live
// ck_quests_mode catalog and refuses anything else with a teaching 422).
//
// The FOUR STATES (the AGENTS.md law — each rendered, never implied):
//   idle     — the default, report (the column's own default): the trigger
//              shows the report question; the hidden input carries `report`
//   open     — the listbox renders the four modes, each with its one-line
//              question
//   selected — a chosen mode: the trigger shows its question, the hidden
//              input carries it, and the terminus line says what a budget
//              stop does in that mode (a checkpoint in report and depth; the
//              declared terminus — done (budget) — in breadth and library)
//   error    — a value outside the four modes (the server never mints one;
//              the column's CHECK forbids it): the vendored Alert names the
//              admitted modes and the next step, and the trigger is marked
//              invalid — the control never guesses a mode
export const QUEST_MODES = ['report', 'depth', 'breadth', 'library'] as const
export type QuestMode = (typeof QUEST_MODES)[number]

export const MODE_QUESTIONS: Record<QuestMode, string> = {
  report: 'report — does this warrant P? (settle each chapter\u2019s claims against the sources)',
  depth: 'depth — what independent LINES support P? (find a second line, not a second copy)',
  breadth: 'breadth — what else could explain this? (posed-but-untouched questions, lightly)',
  library: 'library — what is here? (the map\u2019s never-worked entries, full effort)',
}

const CHECKPOINT_TERMINUS =
  'in this mode a budget stop is a checkpoint: the quest pauses for the operator, never cuts'
const BUDGET_TERMINUS =
  'in this mode the budget is the declared terminus: when it is hit the quest completes done (budget), with the map as what remains'

export function isQuestMode(value: string): value is QuestMode {
  return (QUEST_MODES as readonly string[]).includes(value)
}

export type QuestModeSelectProps = { defaultValue?: string }

export default function QuestModeSelect({ defaultValue = 'report' }: QuestModeSelectProps) {
  const [value, setValue] = useState(defaultValue)
  const known = isQuestMode(value)
  const state = !known ? 'error' : value === defaultValue ? 'idle' : 'selected'

  return (
    <fieldset data-testid="quest-mode" data-state={state} className="space-y-1">
      <legend className="text-xs text-muted-foreground">
        the quest&rsquo;s mode — the question it asks; the work kind follows from it
      </legend>
      <input type="hidden" name="mode" value={value} data-testid="quest-mode-value" />
      <Select value={known ? value : undefined} onValueChange={setValue}>
        <SelectTrigger
          className="w-full"
          aria-label="quest mode"
          aria-invalid={!known}
          data-testid="quest-mode-trigger"
        >
          <SelectValue placeholder="choose the question this quest asks…" />
        </SelectTrigger>
        <SelectContent data-testid="quest-mode-list">
          {QUEST_MODES.map((m) => (
            <SelectItem key={m} value={m}>{MODE_QUESTIONS[m]}</SelectItem>
          ))}
        </SelectContent>
      </Select>
      <p className="text-xs text-muted-foreground" data-testid="quest-mode-terminus">
        {value === 'breadth' || value === 'library' ? BUDGET_TERMINUS : CHECKPOINT_TERMINUS}
      </p>
      {!known && (
        <Alert variant="destructive" data-testid="quest-mode-error">
          <AlertTitle>unknown quest mode</AlertTitle>
          <AlertDescription>
            &ldquo;{value}&rdquo; is not a question this quest can ask — choose one of{' '}
            {QUEST_MODES.join(', ')} (the server refuses any other value).
          </AlertDescription>
        </Alert>
      )}
    </fieldset>
  )
}

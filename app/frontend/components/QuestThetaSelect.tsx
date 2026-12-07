import { useState } from 'react'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert'

// THE θ + STOP SELECT (I47 `theta-replaces-mode`; BRIEF §6 L5/L6, §4.1,
// §4 "what ends a quest") — the create-quest form's two dials, where the
// retired mode select used to be. θ is the SHAPE OF ATTENTION (how wide a
// round works); stop is the TERMINUS AXIS (what ends the quest when nothing
// is owed). They are orthogonal: θ says how the work is done, stop says when
// it is over. θ is read at EVERY boundary, never once at entry, so this door
// sets the quest's default — the runner re-reads it each round, and a
// chapter may override it.
//
// The vendored Select (never a hand-rolled control) rides the NATIVE form
// the way the Frontier page's file-beside select does: a Radix select is not
// a form control, so it is driven by React state and a hidden `name="theta"`
// / `name="stop"` input carries the chosen value to the POST (the server
// validates each value against the LIVE `ck_quests_theta` / `ck_quests_stop`
// catalogs and refuses anything else with a teaching 422; a blank is the
// column's own default).
//
// The FOUR STATES, rendered for EACH control, never implied (AGENTS.md's
// four-states law, read for a form control as idle / open / selected /
// error):
//   idle     — the column default (`balanced` / `scope-complete`): the
//              trigger shows the default's reading, the hidden input carries
//              it
//   open     — the listbox renders the dial, each value with its one-line
//              reading, and the fieldset itself says `data-state="open"`
//   selected — a chosen value: the trigger shows its reading, the hidden
//              input carries it, and the terminus line says what stop means
//              for the quest
//   error    — a value outside the live dial (the server never mints one;
//              the CHECK forbids it): the vendored Alert names the admitted
//              values and the next step, and the trigger is marked invalid —
//              the control never guesses a value
//
// Nothing here maps a θ to a phase kind or restates the band table:
// Kquest::Queries::Theta is the ONE place a θ becomes a band (kind, effort,
// fan-out, traverse order), and the console's re-open kind arrives as a
// server prop. This surface offers the dial and the terminus; the machine
// owns what they mean.
export const THETAS = ['depth', 'balanced', 'breadth'] as const
export type Theta = (typeof THETAS)[number]

export const STOPS = ['scope-complete', 'churn'] as const
export type Stop = (typeof STOPS)[number]

// Each value's one-line reading: the shape of attention it names, never the
// phase kind that follows from it (that mapping is the machine's).
export const THETA_READINGS: Record<Theta, string> = {
  depth: 'depth — warrant first: one direction, worked all the way down',
  balanced:
    'balanced — descend when a question is load-bearing for its parent\u2019s acceptance, fan out ' +
    'when its uncertainty is high; the agent records one line of why',
  breadth: 'breadth — coverage first: read wide and light, grade, close what is still open',
}

export const STOP_READINGS: Record<Stop, string> = {
  'scope-complete': 'scope-complete — the quest is over when the owed set empties',
  churn: 'churn — keep promoting from the map: the quest is over when the map is empty',
}

// What a budget crossing does now (BRIEF §6 L14): a work phase routes to
// synthesis, and the build and the finisher pause at a checkpoint — the
// operator's raise path. It is never a terminus, so no copy here may claim
// the retired budget completion: every quest owes a report, and a quest
// reaches done only through a clean verification.
const BUDGET_IS_A_CHECKPOINT =
  'a budget crossing is not a terminus — a work phase routes to synthesis, and the build and the ' +
  'finisher pause for you at a checkpoint, where the console\u2019s resume door can only raise the caps'

const TERMINUS: Record<Stop, string> = {
  'scope-complete':
    'the owed set emptying ends the quest: it goes to synthesis and its report is written and ' +
    `verified. ${BUDGET_IS_A_CHECKPOINT}.`,
  churn:
    'an empty map ends the quest: while the map still holds never-worked entries the quest keeps ' +
    `promoting from it, lightly, and then goes to synthesis. ${BUDGET_IS_A_CHECKPOINT}.`,
}

// A stop outside the dial states no terminus (the control above refuses it);
// what a crossing does is still true, and still not a completion.
const NO_TERMINUS = `there is no terminus to state — stop is off the dial. ${BUDGET_IS_A_CHECKPOINT}.`

export function isTheta(value: string): value is Theta {
  return (THETAS as readonly string[]).includes(value)
}

export function isStop(value: string): value is Stop {
  return (STOPS as readonly string[]).includes(value)
}

export type QuestThetaSelectProps = { defaultTheta?: string; defaultStop?: string }

type DialProps<V extends string> = {
  name: 'theta' | 'stop'
  legend: string
  values: readonly V[]
  readings: Record<V, string>
  value: string
  known: boolean
  isDefault: boolean
  open: boolean
  onChange: (next: string) => void
  onOpenChange: (open: boolean) => void
  errorTitle: string
  errorFix: string
}

// ONE dial: its fieldset, its hidden native field, the vendored Select and
// its error state. The testids derive from the field's own name, so each
// control is addressable on its own (`quest-theta*` / `quest-stop*`).
function Dial<V extends string>({
  name, legend, values, readings, value, known, isDefault, open, onChange, onOpenChange,
  errorTitle, errorFix,
}: DialProps<V>) {
  const state = !known ? 'error' : open ? 'open' : isDefault ? 'idle' : 'selected'
  return (
    <fieldset data-testid={`quest-${name}`} data-state={state} className="space-y-1">
      <legend className="text-xs text-muted-foreground">{legend}</legend>
      <input type="hidden" name={name} value={value} data-testid={`quest-${name}-value`} />
      <Select value={known ? value : undefined} onValueChange={onChange} onOpenChange={onOpenChange}>
        <SelectTrigger
          className="w-full"
          aria-label={`quest ${name}`}
          aria-invalid={!known}
          data-testid={`quest-${name}-trigger`}
        >
          <SelectValue placeholder="choose…" />
        </SelectTrigger>
        <SelectContent data-testid={`quest-${name}-list`}>
          {values.map((v) => (
            <SelectItem key={v} value={v}>{readings[v]}</SelectItem>
          ))}
        </SelectContent>
      </Select>
      {!known && (
        <Alert variant="destructive" data-testid={`quest-${name}-error`}>
          <AlertTitle>{errorTitle}</AlertTitle>
          <AlertDescription>
            &ldquo;{value}&rdquo; is not on the dial — choose one of {values.join(', ')}.{' '}
            {errorFix}
          </AlertDescription>
        </Alert>
      )}
    </fieldset>
  )
}

export default function QuestThetaSelect({
  defaultTheta = 'balanced', defaultStop = 'scope-complete',
}: QuestThetaSelectProps) {
  const [theta, setTheta] = useState(defaultTheta)
  const [stop, setStop] = useState(defaultStop)
  // Which dial's listbox is open — the OPEN state, held here so the fieldset
  // can say it (Radix's own trigger says it too).
  const [openDial, setOpenDial] = useState<'theta' | 'stop' | null>(null)

  return (
    <div className="space-y-4">
      <Dial
        name="theta"
        legend="the quest’s θ — the shape of attention: how wide a round works"
        values={THETAS}
        readings={THETA_READINGS}
        value={theta}
        known={isTheta(theta)}
        isDefault={theta === defaultTheta}
        open={openDial === 'theta'}
        onChange={setTheta}
        onOpenChange={(o) => setOpenDial(o ? 'theta' : null)}
        errorTitle="unknown θ — not a shape of attention"
        errorFix="the agent reads θ at every boundary, so it has to be a value the machine knows"
      />
      <Dial
        name="stop"
        legend="the quest’s stop — what ends it when nothing is owed"
        values={STOPS}
        readings={STOP_READINGS}
        value={stop}
        known={isStop(stop)}
        isDefault={stop === defaultStop}
        open={openDial === 'stop'}
        onChange={setStop}
        onOpenChange={(o) => setOpenDial(o ? 'stop' : null)}
        errorTitle="unknown stop — not a terminus axis"
        errorFix="the runner reads stop at every boundary, so it has to be a value the machine knows"
      />
      <p className="text-xs text-muted-foreground" data-testid="quest-terminus">
        {isStop(stop) ? TERMINUS[stop] : NO_TERMINUS}
      </p>
    </div>
  )
}

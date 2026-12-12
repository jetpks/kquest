import { Head } from '@inertiajs/react'
import { Button } from '@/components/ui/button'
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { csrfToken } from '@/lib/csrf'
import AppLayout from '@/layouts/AppLayout'
import QuestThetaSelect from '@/components/QuestThetaSelect'

// THE NEW QUEST PAGE (U17/U18, 2026-12-06 — the operator's ruling): the
// create form leaves the Fleet page and becomes its own surface, reached
// from the sidebar. ONE submit: the server creates the quest row AND opens
// the briefing session in the same request, then redirects into the LIVE
// briefing — no create → view → briefing → open-session hop.
//
// The three fixes the operator named:
//   (1) one form submission, landing in a started briefing (server-side);
//   (2) the topic/prompt is a TEXTAREA, never a single-line input;
//   (3) the budget caps carry FILLED DEFAULTS (1024 web calls, 1e9 tokens,
//       $5) — not placeholder text the operator has to retype.
//
// I47 `theta-replaces-mode`: the form's mode select is gone. It carries the
// quest's θ (the shape of attention) and its `stop` (the terminus axis) as two
// dials (QuestThetaSelect), and the budgets card no longer teaches the retired
// budget completion — a crossing routes to synthesis or pauses at a checkpoint
// (BRIEF §6 L14).

export const DEFAULT_WEB_CALL_BUDGET = 1024
export const DEFAULT_TOKEN_BUDGET = 1_000_000_000
export const DEFAULT_SPEND_BUDGET_USD = '5'

export default function NewQuest() {
  return (
    <AppLayout mainClassName="max-w-3xl">
      <Head title="New quest" />
      <div className="space-y-6 py-4">
        <header className="space-y-2">
          <p className="text-xs font-semibold tracking-widest text-primary uppercase">
            new quest
          </p>
          <h1 className="font-heading text-3xl font-semibold tracking-tight">
            Start a quest
          </h1>
          <p className="text-sm text-muted-foreground">
            One submit creates the quest and opens the briefing session — you
            land in the live briefing, where the agent starts from what you
            write here.
          </p>
        </header>

        <form
          data-testid="new-quest-form"
          method="post"
          action="/quests"
          className="space-y-4"
        >
          <input type="hidden" name="_csrf_token" value={csrfToken()} />

          <Card>
            <CardHeader>
              <CardTitle className="text-sm">the question</CardTitle>
              <CardDescription className="text-xs">
                what this quest is after — a question, a thesis to test, a field
                to map; the briefing turns it into the work
              </CardDescription>
            </CardHeader>
            <CardContent className="space-y-4">
              <div className="space-y-1">
                <Label htmlFor="topic" className="text-xs">
                  topic / prompt
                </Label>
                <Textarea
                  id="topic"
                  name="topic"
                  data-testid="topic-input"
                  required
                  rows={6}
                  placeholder="What are you after, and what would count as an answer? A few sentences is enough — the briefing is where it gets sharpened."
                />
              </div>
              <QuestThetaSelect />
            </CardContent>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle className="text-sm">budgets</CardTitle>
              <CardDescription className="text-xs">
                whole-quest lifetime caps — a crossing never completes the
                quest: a work phase routes to synthesis, and the build and the
                finisher pause for you at a checkpoint, where the
                console&rsquo;s resume door can only raise them, never lower
              </CardDescription>
            </CardHeader>
            <CardContent>
              <div className="grid gap-3 sm:grid-cols-3">
                <div className="space-y-1">
                  <Label htmlFor="web_call_budget" className="text-xs">
                    web calls
                  </Label>
                  <Input
                    id="web_call_budget"
                    name="web_call_budget"
                    data-testid="web-budget-input"
                    type="number"
                    min={0}
                    max="2147483647"
                    defaultValue={DEFAULT_WEB_CALL_BUDGET}
                  />
                </div>
                <div className="space-y-1">
                  <Label htmlFor="token_budget" className="text-xs">
                    tokens
                  </Label>
                  <Input
                    id="token_budget"
                    name="token_budget"
                    data-testid="token-budget-input"
                    type="number"
                    min={0}
                    max="9223372036854775807"
                    defaultValue={DEFAULT_TOKEN_BUDGET}
                  />
                </div>
                <div className="space-y-1">
                  <Label htmlFor="spend_budget_usd" className="text-xs">
                    spend (US$)
                  </Label>
                  <Input
                    id="spend_budget_usd"
                    name="spend_budget_usd"
                    data-testid="spend-budget-input"
                    defaultValue={DEFAULT_SPEND_BUDGET_USD}
                  />
                </div>
              </div>
            </CardContent>
          </Card>

          <details
            data-testid="advanced-routing"
            className="space-y-2 rounded-lg border border-border/60 p-3"
          >
            <summary className="cursor-pointer text-sm text-muted-foreground">
              Advanced routing — optional; blank uses the engine&rsquo;s configured defaults
            </summary>
            <p className="text-xs text-muted-foreground">
              model_config routes a phase kind to a configured model — keys:
              decompose · frontier-build · descent · descent-drain · synthesis ·
              verification
            </p>
            <Input
              name="model_config"
              placeholder='e.g. {"synthesis": "<a configured model id>"}'
            />
            <p className="text-xs text-muted-foreground">
              {'process_config sets process knobs — e.g. {"modes": {…}} advisory toggles, {"overlays": "quest-local law text"}'}
            </p>
            <Input
              name="process_config"
              placeholder='e.g. {"modes": {"verification": true}}'
            />
          </details>

          <Button type="submit" data-testid="create-quest-submit">
            Create quest &amp; start the briefing
          </Button>
        </form>
      </div>
    </AppLayout>
  )
}

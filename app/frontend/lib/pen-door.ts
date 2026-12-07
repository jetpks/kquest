// THE PEN'S DOOR SEAM (I54 `pen-liveness`). A pen control is a <form
// method="post" action=…> whose onSubmit calls this hook; nothing else in the
// pen posts. Four rules live here so no call site re-improves them:
//   1. preventDefault is the FIRST statement — a throw must never fall through
//      to a native submit (which would remount the page and eat every other
//      field's draft, the operator's 2026-12-07 complaint);
//   2. the submitter rides the FormData — the Move arrows' `move_to` lives on
//      the BUTTON, so `new FormData(form)` alone turns both arrows into a
//      `no-fields` refusal that looks like a dead control;
//   3. preserveScroll: true — Inertia's visit default resets the scroll
//      (Scroll.reset() when preserveScroll is falsy), which is half of what the
//      operator reported;
//   4. a door's refusal is a 422 with NO x-inertia header, so it never reaches
//      onError: it reaches onHttpException, and only returning false stops
//      Inertia's own dialog printing the raw JSON body at the operator.
import { useState, type FormEvent } from 'react'
import { router } from '@inertiajs/react'
import { csrfToken } from '@/lib/csrf'

// The ONE sentence this app writes about a refusal. Every other line is the
// server's own (`REFUSAL: CLASS: …` names the class and the fix), rendered
// verbatim — never reworded, summarised or prefixed here.
export const DOOR_REFUSAL_FALLBACK =
  'the door refused the request without a reason — reload the briefing, check the quest\'s state and its open session, then try again'

// The server's own line, from an Inertia errors object OR a `{"errors": [...]}`
// 422 body: an array is its lines, an object is its values flattened, blanks
// drop out and the survivors join with one space. Anything unreadable (an empty
// body, an HTML 500 page that does not even name a line) becomes the fallback —
// never a blank slot, never a raw status.
export function refusalLine(errors: unknown): string {
  const lines = Array.isArray(errors)
    ? errors
    : typeof errors === 'string'
      ? [errors]
      : typeof errors === 'object' && errors !== null
        ? Object.values(errors as Record<string, unknown>).flat()
        : []
  const text = lines.map(String).filter((line) => line.trim() !== '').join(' ')
  return text !== '' ? text : DOOR_REFUSAL_FALLBACK
}

export type PenDoorOptions = {
  // The ADD form only: the hard reload this lane removes used to clear that
  // form, and preserved state would leave the last proposal one click away
  // from a duplicate row.
  resetOnSuccess?: boolean
  // The ADD form's stance is useState behind a hidden input, so `reset()`
  // alone cannot clear it.
  onSuccess?: () => void
}

export function usePenDoor(door: string, options: PenDoorOptions = {}): {
  posting: boolean
  refusal: string | null
  submit: (e: FormEvent<HTMLFormElement>) => void
} {
  const [posting, setPosting] = useState(false)
  const [refusal, setRefusal] = useState<string | null>(null)

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    // currentTarget is null once React finishes the dispatch, and onSuccess
    // runs later still — so the form is read NOW and carried in the closure.
    const form = e.currentTarget
    // jsdom and every browser fill `SubmitEvent.submitter` on a real click; a
    // programmatic `form.submit()`-style dispatch leaves it null, and
    // FormData(form, null) is exactly the native payload.
    const submitter = (e.nativeEvent as SubmitEvent).submitter as HTMLButtonElement | null
    const data = new FormData(form, submitter)
    // Every pen form already carries the hidden `_csrf_token` (the landed DOM
    // contract); the append is the house belt-and-braces for a control that
    // does not, and it is a no-op for the ten.
    if (!data.has('_csrf_token')) data.append('_csrf_token', csrfToken())

    setPosting(true)
    setRefusal(null)
    router.post(door, data, {
      preserveScroll: true,
      onFinish: () => setPosting(false),
      onSuccess: () => {
        if (options.resetOnSuccess) form.reset()
        options.onSuccess?.()
      },
      onError: (errors: unknown) => setRefusal(refusalLine(errors)),
      // The 422 the doors answer with carries no x-inertia header, so the
      // client never reaches onError: it lands here, and `false` is what keeps
      // Inertia's dialog (the raw body in a modal) off the operator's screen.
      // `data` is typed `string` but this path hands over the parsed body —
      // so the read widens before it narrows.
      onHttpException: (response) => {
        const body: unknown = response.data
        const errors =
          typeof body === 'object' && body !== null && 'errors' in body
            ? (body as { errors: unknown }).errors
            : body
        setRefusal(refusalLine(errors))
        return false
      },
    })
  }

  return { posting, refusal, submit }
}

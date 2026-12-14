// THE PEN'S DOOR SEAM (I54 `pen-liveness`). A pen control is a <form
// method="post" action=…> whose onSubmit calls this hook; nothing else in the
// pen posts. Five rules live here so no call site re-improves them:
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
//      Inertia's own dialog printing the raw JSON body at the operator;
//   5. off-turn (I58 `pen-turn-and-fold`) the submit cancels and posts nothing
//      — the disabled fields are what the operator sees, this guard is what a
//      stale click or a second tab meets (a dispatched submit event is not
//      stopped by a disabled button: only a click on one fires nothing).
import { createContext, useCallback, useContext, useEffect, useRef, useState,
         type FormEvent, type RefObject } from 'react'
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

// ONE registry entry per hand-off form (I58 §S2.3): `order` fixes the save
// sequence (document order, the title ranked LAST in its card, D9); `dirty`
// is the form's own notion of a draft; `data()` reads the form's bytes NOW;
// `save(data)` is the visit through the form's own door, resolved `true` when
// it lands and `false` when it is refused or cancelled (the door's own
// `refusal` is set by then).
export type PenHandoffEntry = {
  order: string
  dirty: () => boolean
  data: () => FormData
  save: (data: FormData) => Promise<boolean>
}

// The turn context the PAGE provides (I58 §S2.2): `operatorsTurn` closes the
// pen off-turn and `register` is the composer's path to the dirty forms — the
// hand-off's registry, a context/ref map, never a JSON side-channel. The
// default is the operator's turn (D13): a pen mounted without a page — the two
// component suites' mounts — reads open; the page is the only production mount
// and always provides.
export type PenTurn = {
  operatorsTurn: boolean
  register: (entry: PenHandoffEntry) => () => void
}

export const PenTurnContext = createContext<PenTurn>({
  operatorsTurn: true,
  register: () => () => {},
})

export type PenDoorOptions = {
  // The ADD form only: the hard reload this lane removes used to clear that
  // form, and preserved state would leave the last proposal one click away
  // from a duplicate row.
  resetOnSuccess?: boolean
  // The ADD form's stance is useState behind a hidden input, so `reset()`
  // alone cannot clear it.
  onSuccess?: () => void
  // The five hand-off forms only (I58 §S2.3): registering puts the form in
  // the page's registry. `order` is the document-order key (the title's rank
  // LAST in its card, D9); `dirty` is handed the form element and answers
  // whether the operator has a draft in it (a dial: its choice differs from
  // the last value the server confirmed — a reason alone records nothing, D10).
  handoff?: { order: string; dirty: (form: HTMLFormElement) => boolean }
}

export function usePenDoor(door: string, options: PenDoorOptions = {}): {
  posting: boolean
  refusal: string | null
  submit: (e: FormEvent<HTMLFormElement>) => void
  offTurn: boolean
  ref: RefObject<HTMLFormElement | null>
} {
  const { operatorsTurn, register } = useContext(PenTurnContext)
  const [posting, setPosting] = useState(false)
  const [refusal, setRefusal] = useState<string | null>(null)
  // The hand-off reads the form's bytes through this ref (§S2.4). The page
  // closes the pen before the first save, and a disabled field is EXCLUDED
  // from FormData (measured in jsdom), so the bytes must be read while the
  // fields are still open — every `data()` runs off this ref.
  const ref = useRef<HTMLFormElement | null>(null)
  // The call sites build `options` inline, so its identity changes every
  // render; the funnel reads the LATEST through a ref and keeps its own
  // identities stable for the registration effect below.
  const optionsRef = useRef(options)
  optionsRef.current = options

  // The ONE visit body, shared by the operator's submit and the hand-off's
  // save: same preserveScroll, same refusal paths, same reset arms. `done`
  // resolves the save's promise; the submit ignores it.
  const visit = useCallback((data: FormData, form: HTMLFormElement | null, done: (landed: boolean) => void) => {
    router.post(door, data, {
      preserveScroll: true,
      onFinish: () => setPosting(false),
      onSuccess: () => {
        if (optionsRef.current.resetOnSuccess && form) form.reset()
        optionsRef.current.onSuccess?.()
        done(true)
      },
      onError: (errors: unknown) => {
        setRefusal(refusalLine(errors))
        done(false)
      },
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
        done(false)
        return false
      },
    })
  }, [door])

  // The hand-off's save (I58 §S2.3): the visit through this form's own door,
  // resolved `true` when it lands and `false` when it is refused. It does NOT
  // read the turn — the page calls it while the pen is closed, which is the
  // hand-off's whole point.
  const save = useCallback((data: FormData) => {
    return new Promise<boolean>((resolve) => {
      if (!data.has('_csrf_token')) data.append('_csrf_token', csrfToken())
      setPosting(true)
      setRefusal(null)
      visit(data, ref.current, resolve)
    })
  }, [visit])

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    // RULE 5: off-turn, the submit cancels and posts nothing.
    if (!operatorsTurn) return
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
    visit(data, form, () => {})
  }

  // THE HAND-OFF REGISTRATION (I58 §S2.3): the five hand-off forms put their
  // entry in the page's registry; every other door registers nothing (the add
  // form, the move arrows, the lifecycle pair, the staged disposals, Finalize
  // — D11). The closures read the LATEST options through the ref, so a draft
  // typed after the mount is still seen at send time.
  useEffect(() => {
    if (!optionsRef.current.handoff) return
    return register({
      order: optionsRef.current.handoff.order,
      dirty: () => {
        const handoff = optionsRef.current.handoff
        return !!handoff && !!ref.current && handoff.dirty(ref.current)
      },
      data: () => new FormData(ref.current as HTMLFormElement),
      save,
    })
  }, [register, save])

  return { posting, refusal, submit, offTurn: !operatorsTurn, ref }
}

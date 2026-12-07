// A JSON tokenizer for the tool rows' code blocks (2026-12-01, the
// operator: "most of our tool inputs are json — syntax highlight the tool
// inputs as json"). Hand-rolled on purpose: JSON's grammar is small enough
// to scan in a few lines, this needs no dependency (the registry's
// code-block highlighting hook pulls `shiki`), it is synchronous, and —
// unlike a grammar highlighter — it degrades gracefully on PARTIAL JSON,
// which is exactly what a tool call's arguments are while they stream.
// Anything it cannot read as JSON comes back as plain `text` runs, so a
// non-JSON payload renders unchanged.

export type JsonTokenType = 'key' | 'str' | 'num' | 'lit' | 'punct' | 'text'
export type JsonToken = { type: JsonTokenType; value: string }

const NUMBER = /-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?/y
const LITERAL = /true\b|false\b|null\b/y

export function tokenizeJson(source: string): JsonToken[] {
  const tokens: JsonToken[] = []
  const push = (type: JsonTokenType, value: string) => {
    const last = tokens[tokens.length - 1]
    if (last && last.type === type) last.value += value
    else tokens.push({ type, value })
  }
  let i = 0
  while (i < source.length) {
    const ch = source[i]
    // a string — a KEY when the next non-space char is ':' (and the string
    // closed); an unterminated string (still streaming) is a value string
    if (ch === '"') {
      let j = i + 1
      let closed = false
      while (j < source.length) {
        if (source[j] === '\\') j += 2
        else if (source[j] === '"') {
          closed = true
          break
        } else j += 1
      }
      const end = closed ? j + 1 : source.length
      let k = end
      while (k < source.length && /\s/.test(source[k])) k += 1
      const isKey = closed && source[k] === ':'
      push(isKey ? 'key' : 'str', source.slice(i, end))
      i = end
      continue
    }
    if (ch === '-' || (ch >= '0' && ch <= '9')) {
      NUMBER.lastIndex = i
      const m = NUMBER.exec(source)
      if (m) {
        push('num', m[0])
        i += m[0].length
        continue
      }
    }
    if (ch >= 'a' && ch <= 'z') {
      LITERAL.lastIndex = i
      const m = LITERAL.exec(source)
      if (m) {
        push('lit', m[0])
        i += m[0].length
        continue
      }
    }
    if (ch === '{' || ch === '}' || ch === '[' || ch === ']' || ch === ',' || ch === ':') {
      push('punct', ch)
      i += 1
      continue
    }
    // whitespace and anything else: plain text up to the next structural
    // character (a non-JSON payload stays itself)
    let j = i + 1
    while (j < source.length && !'"-0123456789{}[],:'.includes(source[j])) j += 1
    push('text', source.slice(i, j))
    i = j
  }
  return tokens
}

// Does this read as JSON at all? Applied to OUTPUTS only (an input is
// JSON by construction — `JSON.generate(args)`); a result whose content is
// prose, a REFUSAL line or a parcel stays plain.
export function looksLikeJson(source: string): boolean {
  const head = source.trimStart()[0]
  if (head !== '{' && head !== '[' && head !== '"') return false
  return tokenizeJson(source).some((t) => t.type === 'key' || t.type === 'str' || t.type === 'num' || t.type === 'lit')
}

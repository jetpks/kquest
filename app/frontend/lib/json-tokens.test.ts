import { describe, expect, it } from 'vitest'
import { looksLikeJson, tokenizeJson } from './json-tokens'

// The tool rows' JSON highlighting: a small hand-rolled tokenizer — keys,
// strings, numbers, literals, punctuation — that reads PARTIAL JSON (a call's
// arguments while they stream) and leaves anything that is not JSON as text.
const types = (src: string) => tokenizeJson(src).map((t) => `${t.type}:${t.value}`)

describe('tokenizeJson', () => {
  it('reads an object: keys, strings, numbers, literals, punctuation, whitespace', () => {
    expect(types('{"src":"C1","n":-1.5e2,"on":true,"x":null,"list":[1,"a"]}')).toEqual([
      'punct:{',
      'key:"src"',
      'punct::',
      'str:"C1"',
      'punct:,',
      'key:"n"',
      'punct::',
      'num:-1.5e2',
      'punct:,',
      'key:"on"',
      'punct::',
      'lit:true',
      'punct:,',
      'key:"x"',
      'punct::',
      'lit:null',
      'punct:,',
      'key:"list"',
      'punct::[', // adjacent punctuation of one kind merges into a run
      'num:1',
      'punct:,',
      'str:"a"',
      'punct:]}',
    ])
  })

  it('keeps whitespace as text runs and merges adjacent tokens of one kind', () => {
    expect(types('{\n  "a": 1\n}')).toEqual(['punct:{', 'text:\n  ', 'key:"a"', 'punct::', 'text: ', 'num:1', 'text:\n', 'punct:}'])
  })

  it('reads PARTIAL JSON — the arguments of a call still streaming', () => {
    // an unterminated string is a value string; a key is a key only once it closes
    expect(types('{"query":"decay')).toEqual(['punct:{', 'key:"query"', 'punct::', 'str:"decay'])
    expect(types('{"query"')).toEqual(['punct:{', 'str:"query"'])
  })

  it('handles escaped quotes and backslashes inside strings', () => {
    expect(types('{"q":"a \\"b\\" \\\\ c","k":1}')).toEqual([
      'punct:{',
      'key:"q"',
      'punct::',
      'str:"a \\"b\\" \\\\ c"',
      'punct:,',
      'key:"k"',
      'punct::',
      'num:1',
      'punct:}',
    ])
  })

  it('leaves a non-JSON payload as itself', () => {
    const text = 'REFUSAL: UNKNOWN-NODE: E1 does not exist\nretry with K3'
    expect(tokenizeJson(text).map((t) => t.value).join('')).toBe(text) // lossless
    expect(looksLikeJson(text)).toBe(false) // and never highlighted as JSON
    expect(looksLikeJson('{"a":1}')).toBe(true)
    expect(looksLikeJson('plain "quoted" words')).toBe(false) // quotes alone are not JSON
  })
})

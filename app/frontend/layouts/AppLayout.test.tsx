import { afterEach, describe, expect, it } from 'vitest'

// The sidebar's remembered state (operator, 2026-12-06): the shadcn provider
// writes `sidebar_state` on every toggle and takes its initial state as
// `defaultOpen`. The vendored default is `true`, so a refresh re-opened a
// collapsed rail; the layout now seeds it from the cookie.
import { sidebarDefaultOpen } from './AppLayout'

function clearCookie() {
  document.cookie = 'sidebar_state=; path=/; max-age=0'
}

describe('AppLayout — the remembered sidebar state', () => {
  afterEach(clearCookie)

  it('defaults to open when the cookie is absent', () => {
    clearCookie()
    expect(sidebarDefaultOpen()).toBe(true)
  })

  it("reads the provider's cookie: collapsed stays collapsed across a page load", () => {
    document.cookie = 'sidebar_state=false; path=/'
    expect(sidebarDefaultOpen()).toBe(false)
    document.cookie = 'sidebar_state=true; path=/'
    expect(sidebarDefaultOpen()).toBe(true)
  })

  it('ignores unrelated cookies that merely contain the name', () => {
    clearCookie()
    document.cookie = 'not_sidebar_state=false; path=/'
    expect(sidebarDefaultOpen()).toBe(true)
  })
})

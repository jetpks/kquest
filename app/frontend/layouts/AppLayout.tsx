import { useEffect, useRef } from 'react'
import { usePage } from '@inertiajs/react'
import type { ReactNode } from 'react'
import { LogInIcon } from 'lucide-react'
import { toast } from 'sonner'

import { AppSidebar } from '@/components/app-sidebar'
import { Button } from '@/components/ui/button'
import { Separator } from '@/components/ui/separator'
import {
  SidebarInset,
  SidebarProvider,
  SidebarTrigger,
} from '@/components/ui/sidebar'
import { Toaster } from '@/components/ui/sonner'
import { TooltipProvider } from '@/components/ui/tooltip'
import { csrfToken } from '@/lib/csrf'
import type { SharedProps } from '@/types'

// The mission-control shell (shadcn sidebar-07, Inertia-adapted): icon
// sidebar + inset header. Sidebar groups are workflow stages (Fleet /
// Quests / Ops — see app-sidebar.tsx); the header carries the page title
// and, when anonymous, one native sign-in door per enabled OAuth provider.
// Flash surfaces as sonner toasts.
const QUEST_SURFACE: Record<string, string> = {
  '': 'Quest',
  console: 'Console',
  briefing: 'Briefing',
  frontier: 'Frontier',
  graph: 'Graph',
  costs: 'Costs',
  report: 'Report',
}

function titleFromUrl(url: string): string {
  if (url === '/') return 'Fleet'
  const parts = url.split('/').filter(Boolean)
  if (parts[0] === 'quests' && parts[1]) return QUEST_SURFACE[parts[2] ?? ''] ?? 'Quest'
  if (parts[0] === 'alerts') return 'Alerts'
  return 'Kquest'
}

export default function AppLayout({
  children,
  mainClassName = 'max-w-5xl',
}: {
  children: ReactNode
  // Width of the centered content column; pages narrow/widen it as needed.
  mainClassName?: string
}) {
  const { flash, current_user, oauth_providers } = usePage<SharedProps>().props
  const { url } = usePage()
  const providers = oauth_providers ?? ['github']

  // Fire each flash payload once — the ref guard keeps React StrictMode's
  // dev double-mount from doubling the toast.
  const flashKey = flash?.notice
    ? `notice:${flash.notice}`
    : flash?.alert
      ? `alert:${flash.alert}`
      : null
  const firedRef = useRef<string | null>(null)
  useEffect(() => {
    if (!flashKey || firedRef.current === flashKey) return
    firedRef.current = flashKey
    if (flash?.notice) toast.success(flash.notice)
    else if (flash?.alert) toast.error(flash.alert)
  }, [flashKey, flash?.notice, flash?.alert])

  // Native full-page POST — NOT Inertia. The OmniAuth request phase
  // requires POST + CSRF, and the browser must follow the cross-origin
  // 302 to the provider (an Inertia XHR cannot). One door per enabled
  // provider — github by default, `developer` when enabled.
  const signInDoor = (provider: string, label: string, variant?: 'outline') => (
    <form action={`/auth/${provider}`} method="post">
      <input type="hidden" name="_csrf_token" value={csrfToken()} />
      <Button type="submit" size="sm" variant={variant}>
        <LogInIcon /> {label}
      </Button>
    </form>
  )

  return (
    <TooltipProvider>
      <SidebarProvider>
        <AppSidebar />
        <SidebarInset>
          <header className="flex h-16 shrink-0 items-center gap-2 border-b px-4 transition-[width,height] group-data-[collapsible=icon]/sidebar-wrapper:h-12 md:gap-3">
            {/* The desktop collapse/expand trigger lives in the sidebar
                footer (U15); the header keeps one for MOBILE, where the rail
                is a Sheet whose only opener is this button. */}
            <SidebarTrigger className="-ml-1 md:hidden" />
            <Separator orientation="vertical" className="h-4 md:hidden" />
            <div className="ml-1 hidden text-sm font-medium sm:block">
              {titleFromUrl(url)}
            </div>
            {!current_user && (
              <div className="ml-auto flex items-center gap-2">
                {providers.includes('github') &&
                  signInDoor('github', 'Sign in with GitHub')}
                {providers.includes('developer') &&
                  signInDoor('developer', 'Dev sign-in', 'outline')}
              </div>
            )}
          </header>

          <main className={`mx-auto flex-1 ${mainClassName} px-6 py-6`}>
            {children}
          </main>
        </SidebarInset>
      </SidebarProvider>
      <Toaster />
    </TooltipProvider>
  )
}

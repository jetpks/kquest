"use client"

import * as React from "react"

import { Link, usePage } from "@inertiajs/react"
import { ActivityIcon, LayoutDashboardIcon, MountainIcon, PlusIcon } from "lucide-react"

import { NavUser } from "@/components/nav-user"
import {
  Sidebar,
  SidebarContent,
  SidebarFooter,
  SidebarGroup,
  SidebarGroupContent,
  SidebarGroupLabel,
  SidebarHeader,
  SidebarMenu,
  SidebarMenuButton,
  SidebarMenuItem,
  SidebarRail,
  SidebarTrigger,
} from "@/components/ui/sidebar"
import type { SharedProps } from "@/types"

// The mission-control shell's primary navigation, grouped by workflow stage:
// FLEET (what's running) → QUESTS (the dynamic rail — sidebar_quests shared
// prop, the operator's live quests, newest activity first) → OPS (what's
// wrong). Quest links land on the CONSOLE — the operator's home surface for
// every quest state (live view while running, steering doors otherwise);
// the read view (Show) hangs off the console header. Knowledge surfaces
// (frontier/graph/report) are quest-scoped and hang off each quest, not off
// the rail. When a project wants collapsible groups, `npx shadcn add
// sidebar-07` re-vendors nav-main.tsx from the registry.

// State badge coloring: active = green dot, paused = amber, terminal states
// (complete/stopped) = muted. The quest's state is operational information,
// not decoration.
const STATE_DOT: Record<string, string> = {
  active: "bg-primary",
  paused: "bg-chart-3",
  complete: "bg-muted-foreground/40",
  stopped: "bg-muted-foreground/40",
  archived: "bg-muted-foreground/40",
}

// The I11 standby marker's derived line (a MARKER, never a lifecycle state):
// an active quest parked behind the saturated inference thread renders
// "waiting for inference since X" — X is the marker's local time. The phrase
// is byte-frozen; semantic tokens only.
function standbyLine(since: string): string {
  return `waiting for inference since ${new Date(since).toLocaleTimeString()}`
}

export function AppSidebar({ ...props }: React.ComponentProps<typeof Sidebar>) {
  const { current_user, sidebar_quests } = usePage<SharedProps>().props
  const { url } = usePage()

  return (
    <Sidebar collapsible="icon" {...props}>
      <SidebarHeader>
        <SidebarMenu>
          <SidebarMenuItem>
            <SidebarMenuButton size="lg" asChild>
              <Link href="/">
                <div className="flex size-8 shrink-0 items-center justify-center rounded-lg bg-primary text-primary-foreground">
                  <MountainIcon className="size-4" />
                </div>
                <div className="grid flex-1 text-left text-sm leading-tight">
                  <span className="truncate font-semibold">Kquest</span>
                  <span className="truncate text-xs text-muted-foreground">
                    claim-graph knowledge factory
                  </span>
                </div>
              </Link>
            </SidebarMenuButton>
          </SidebarMenuItem>
        </SidebarMenu>
      </SidebarHeader>

      <SidebarContent>
        <SidebarGroup>
          <SidebarGroupContent>
            <SidebarMenu>
              <SidebarMenuItem>
                <SidebarMenuButton
                  asChild
                  tooltip="Fleet"
                  isActive={url === "/"}
                >
                  <Link href="/">
                    <LayoutDashboardIcon />
                    <span>Fleet</span>
                  </Link>
                </SidebarMenuButton>
              </SidebarMenuItem>
            </SidebarMenu>
          </SidebarGroupContent>
        </SidebarGroup>

        <SidebarGroup>
          <SidebarGroupLabel>Quests</SidebarGroupLabel>
          <SidebarGroupContent>
            <SidebarMenu>
              {/* U17 (2026-12-06): the create door lives here, not on the
                  Fleet page — its own page (/quests/new), one submit into a
                  live briefing. */}
              <SidebarMenuItem>
                <SidebarMenuButton
                  asChild
                  tooltip="New quest"
                  isActive={url === "/quests/new"}
                >
                  <Link href="/quests/new">
                    <PlusIcon />
                    <span>New quest</span>
                  </Link>
                </SidebarMenuButton>
              </SidebarMenuItem>
              {(sidebar_quests?.quests ?? []).map((quest) => (
                <SidebarMenuItem key={quest.id}>
                  <SidebarMenuButton
                    asChild
                    tooltip={quest.topic}
                    isActive={url.startsWith(`/quests/${quest.id}`)}
                  >
                    <Link href={`/quests/${quest.id}/console`}>
                      {/* The dot rides a 16px icon column so its CENTRE lines
                          up with the lucide icons above and below it (Fleet,
                          New quest, Alerts): a bare 8px dot at flex-start
                          aligned its left edge with their left edge and read
                          ~4px left of centre — and in icon mode the column IS
                          the collapsed button's 16px content box, so the dot
                          centres there too (operator, 2026-12-06). */}
                      <span className="flex size-4 shrink-0 items-center justify-center">
                        <span
                          className={`size-2 rounded-full ${
                            STATE_DOT[quest.state] ?? "bg-muted-foreground/40"
                          }`}
                        />
                      </span>
                      <span className="truncate group-data-[collapsible=icon]:hidden">
                        {quest.topic}
                      </span>
                    </Link>
                  </SidebarMenuButton>
                  {quest.state === 'active' && quest.awaiting_inference_since && (
                    <div className="px-2 text-xs text-muted-foreground group-data-[collapsible=icon]:hidden">
                      {standbyLine(quest.awaiting_inference_since)}
                    </div>
                  )}
                </SidebarMenuItem>
              ))}
              {(!sidebar_quests || sidebar_quests.quests.length === 0) && (
                <span className="px-2 text-xs text-muted-foreground">
                  No quests yet — start one from the New quest page.
                </span>
              )}
            </SidebarMenu>
          </SidebarGroupContent>
        </SidebarGroup>

        <SidebarGroup>
          <SidebarGroupLabel>Ops</SidebarGroupLabel>
          <SidebarGroupContent>
            <SidebarMenu>
              <SidebarMenuItem>
                <SidebarMenuButton
                  asChild
                  tooltip="Alerts"
                  isActive={url.startsWith("/alerts")}
                >
                  <Link href="/alerts">
                    <ActivityIcon />
                    <span>Alerts</span>
                  </Link>
                </SidebarMenuButton>
              </SidebarMenuItem>
            </SidebarMenu>
          </SidebarGroupContent>
        </SidebarGroup>
      </SidebarContent>

      {/* The collapse/expand trigger lives HERE (U15, 2026-12-06, operator
          ruling): the header copy meant scrolling to the top of the page to
          collapse the rail. The footer sits outside the scrolling
          SidebarContent, so the control is always reachable — right-aligned
          when expanded, centered in icon mode. The header keeps a trigger
          for MOBILE only (the rail is a Sheet there and needs its opener). */}
      <SidebarFooter className="gap-2">
        <div className="flex justify-end px-1 group-data-[collapsible=icon]:justify-center">
          <SidebarTrigger data-testid="sidebar-toggle" />
        </div>
        {current_user && (
          <NavUser
            user={{
              username: current_user.username,
              avatar_url: current_user.avatar_url,
            }}
          />
        )}
      </SidebarFooter>
      <SidebarRail />
    </Sidebar>
  )
}

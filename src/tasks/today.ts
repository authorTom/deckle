import { addDaysStr, parseDateStr } from './dates'
import type { Priority, Task } from './types'

/** The most segments the sidebar's progress bar draws before it starts to scale. */
export const MAX_SEGMENTS = 12

export interface TodaySummary {
  /** Tasks on today's list: still open and due by today, or finished today. */
  total: number
  /** Of those, how many were finished today. */
  done: number
  /** One flag per segment of the progress bar, done ones first. */
  segments: boolean[]
  /** The task to do next: highest priority, then the most overdue. */
  next: { id: string; title: string; priority: Priority } | null
}

/**
 * What the sidebar's Today card shows, from the same definition of "today" the
 * Tasks panel uses: everything outstanding that is due today or earlier. Tasks
 * finished today stay on the list as done, so the count reads as progress
 * through the day rather than shrinking towards nothing.
 *
 * A recurring task completed today has already rolled forward to its next
 * date, so it leaves today's list rather than counting as done. That matches
 * what the Today view shows.
 *
 * Returns null when nothing is due today, which is the card's cue to hide.
 */
export function summariseToday(tasks: Task[], today: string): TodaySummary | null {
  const start = parseDateStr(today).getTime()
  // The next local midnight, not start + 24h: on a clock-change day those differ.
  const end = parseDateStr(addDaysStr(today, 1)).getTime()
  const live = tasks.filter((t) => !t.deletedAt && t.due && t.due <= today)
  const open = live.filter((t) => !t.completedAt)
  const doneToday = live.filter((t) => t.completedAt && t.completedAt >= start && t.completedAt < end)

  const total = open.length + doneToday.length
  if (total === 0) return null
  const done = doneToday.length

  const count = Math.min(total, MAX_SEGMENTS)
  const filled = total <= MAX_SEGMENTS ? done : Math.round((done / total) * MAX_SEGMENTS)
  const segments = Array.from({ length: count }, (_, i) => i < filled)

  const [first] = [...open].sort(
    (a, b) =>
      a.priority - b.priority ||
      (a.due ?? '').localeCompare(b.due ?? '') ||
      a.createdAt - b.createdAt,
  )

  return {
    total,
    done,
    segments,
    next: first ? { id: first.id, title: first.title, priority: first.priority } : null,
  }
}

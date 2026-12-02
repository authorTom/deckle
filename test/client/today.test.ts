import { describe, expect, it } from 'vitest'
import { MAX_SEGMENTS, summariseToday } from '../../src/tasks/today'
import { parseDateStr } from '../../src/tasks/dates'
import type { Task } from '../../src/tasks/types'

const TODAY = '2026-12-02'
const NOON = parseDateStr(TODAY).getTime() + 12 * 60 * 60 * 1000

let n = 0
function task(patch: Partial<Task>): Task {
  n += 1
  return {
    id: `t${n}`,
    title: `Task ${n}`,
    projectId: null,
    due: TODAY,
    priority: 4,
    recurrence: null,
    completedAt: null,
    createdAt: n,
    ...patch,
  }
}

describe('summariseToday', () => {
  it('is null when nothing is due today, so the card hides', () => {
    expect(summariseToday([], TODAY)).toBeNull()
    expect(summariseToday([task({ due: '2026-12-03' }), task({ due: null })], TODAY)).toBeNull()
  })

  it('counts open tasks due by today, and those finished today as done', () => {
    const s = summariseToday(
      [
        task({}),
        task({ due: '2026-11-30' }), // overdue: still today's business
        task({ completedAt: NOON }),
        task({ completedAt: NOON - 24 * 60 * 60 * 1000 }), // finished yesterday: gone
        task({ deletedAt: NOON }), // in the bin: gone
        task({ due: '2026-12-05' }), // later: not today
      ],
      TODAY,
    )!
    expect(s.total).toBe(3)
    expect(s.done).toBe(1)
    expect(s.segments).toEqual([true, false, false])
  })

  it('picks the next task by priority, then the most overdue', () => {
    const s = summariseToday(
      [
        task({ title: 'Low', priority: 4, due: '2026-11-01' }),
        task({ title: 'Urgent today', priority: 1 }),
        task({ title: 'Urgent overdue', priority: 1, due: '2026-11-28' }),
        task({ title: 'Done', priority: 1, completedAt: NOON }),
      ],
      TODAY,
    )!
    expect(s.next).toMatchObject({ title: 'Urgent overdue', priority: 1 })
  })

  it('has no next task once everything due is done', () => {
    const s = summariseToday([task({ completedAt: NOON }), task({ completedAt: NOON })], TODAY)!
    expect(s.done).toBe(2)
    expect(s.next).toBeNull()
  })

  it('scales a long list down to a fixed number of segments', () => {
    const tasks = Array.from({ length: 24 }, (_, i) => task({ completedAt: i < 6 ? NOON : null }))
    const s = summariseToday(tasks, TODAY)!
    expect(s.segments).toHaveLength(MAX_SEGMENTS)
    expect(s.segments.filter(Boolean)).toHaveLength(3)
  })
})

import { addDaysStr, parseDateStr, toDateStr, todayStr } from '../tasks/dates'

interface WeekStripProps {
  /** The day being looked at; the strip shows the week it falls in. */
  selected: string
  onSelect: (date: string) => void
  /** Dates (YYYY-MM-DD) with at least one open task, which get a dot. */
  markedDates: Set<string>
}

/** Monday of the week a date falls in, Monday-first like the month grid. */
function mondayOf(date: string): string {
  const d = parseDateStr(date)
  const back = (d.getDay() + 6) % 7
  return toDateStr(new Date(d.getFullYear(), d.getMonth(), d.getDate() - back))
}

/**
 * One week of days as large buttons — the planner's everyday calendar. Most
 * planning happens inside the coming few days, and a month grid spends most of
 * its space on the weeks either side of them; the full month is still a
 * toggle away for planning further out.
 *
 * Today is filled with the accent wherever it appears. The selected day, when
 * it isn't today, is outlined in it.
 */
export default function WeekStrip({ selected, onSelect, markedDates }: WeekStripProps) {
  const today = todayStr()
  const start = mondayOf(selected)
  const days = Array.from({ length: 7 }, (_, i) => addDaysStr(start, i))

  return (
    <div className="week-strip" role="group" aria-label="This week">
      {days.map((date) => {
        const d = parseDateStr(date)
        const weekday = d.toLocaleDateString('en-GB', { weekday: 'short' })
        const month = d.toLocaleDateString('en-GB', { month: 'long' })
        const marked = markedDates.has(date)
        return (
          <button
            key={date}
            type="button"
            className={[
              'week-day',
              date === today ? 'today' : '',
              date === selected ? 'selected' : '',
            ]
              .filter(Boolean)
              .join(' ')}
            aria-pressed={date === selected}
            onClick={() => onSelect(date)}
          >
            {/* The name is what shows, "Wed 2", with the rest said unseen —
                so it always contains its visible text. */}
            <span className="week-day-name">{weekday}</span>{' '}
            <span className="week-day-num">{d.getDate()}</span>
            <span className="visually-hidden">
              {` ${month}${date === today ? ', today' : ''}${marked ? ', tasks due' : ''}`}
            </span>
            <span className={`week-day-dot${marked ? ' on' : ''}`} aria-hidden="true" />
          </button>
        )
      })}
    </div>
  )
}

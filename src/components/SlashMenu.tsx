import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import type { Editor } from '@tiptap/react'
import {
  matchSlashCommands,
  slashQueryAt,
  type SlashCommand,
  type SlashContext,
} from '../editor/slashCommands'

interface SlashMenuProps {
  editor: Editor | null
  app: SlashContext
}

interface Trigger {
  query: string
  /** Document position of the `/`. */
  from: number
  left: number
  /** Caret top and bottom, so the menu can open above when there's no room below. */
  top: number
  bottom: number
}

/** Room the menu needs below the caret before it opens above instead. */
const MENU_ROOM = 280

/**
 * The menu that appears on typing `/` at the start of a line or after a space.
 *
 * Like the `[[` picker it sits over the page rather than in the document, so
 * nothing changes until a command is picked: Escape, or typing on past a
 * query nothing matches, leaves the slash as an ordinary character.
 */
export default function SlashMenu({ editor, app }: SlashMenuProps) {
  const [trigger, setTrigger] = useState<Trigger | null>(null)
  const [index, setIndex] = useState(0)
  // The slash Escape was pressed on. It stays plain text until the caret
  // leaves it, rather than reopening on the very next keystroke.
  const dismissed = useRef<number | null>(null)
  const appRef = useRef(app)
  appRef.current = app

  useEffect(() => {
    if (!editor) return
    const sync = () => {
      const { selection } = editor.state
      const { $from, empty } = selection
      if (!empty || !$from.parent.isTextblock || $from.parent.type.spec.code) {
        dismissed.current = null
        return setTrigger(null)
      }
      // Code is literal: `/usr/bin` in an inline code span is a path.
      if ($from.marks().some((m) => m.type.name === 'code')) return setTrigger(null)
      const before = $from.parent.textBetween(
        Math.max(0, $from.parentOffset - 40),
        $from.parentOffset,
        undefined,
        '￼',
      )
      const found = slashQueryAt(before)
      if (!found) {
        dismissed.current = null
        return setTrigger(null)
      }
      const from = $from.pos - found.length
      if (dismissed.current === from) return setTrigger(null)
      const coords = editor.view.coordsAtPos(from)
      setTrigger({ query: found.query, from, left: coords.left, top: coords.top, bottom: coords.bottom })
    }
    sync()
    editor.on('update', sync)
    editor.on('selectionUpdate', sync)
    return () => {
      editor.off('update', sync)
      editor.off('selectionUpdate', sync)
    }
  }, [editor])

  const matches = useMemo(
    () => (trigger ? matchSlashCommands(trigger.query) : []),
    [trigger],
  )

  // A new slash, or a new query, starts the selection back at the best match.
  useEffect(() => setIndex(0), [trigger?.from, trigger?.query])

  const pick = useCallback(
    (command: SlashCommand) => {
      if (!editor || !trigger) return
      editor
        .chain()
        .focus()
        .deleteRange({ from: trigger.from, to: editor.state.selection.from })
        .run()
      setTrigger(null)
      command.run(editor, appRef.current)
    },
    [editor, trigger],
  )

  // Navigation keys are taken before ProseMirror sees them, while the menu shows.
  useEffect(() => {
    if (!editor || !trigger || matches.length === 0) return
    const dom = editor.view.dom
    const onKey = (e: KeyboardEvent) => {
      if (e.isComposing) return
      if (e.key === 'ArrowDown') {
        e.preventDefault()
        setIndex((i) => (i + 1) % matches.length)
      } else if (e.key === 'ArrowUp') {
        e.preventDefault()
        setIndex((i) => (i - 1 + matches.length) % matches.length)
      } else if (e.key === 'Enter' || e.key === 'Tab') {
        e.preventDefault()
        e.stopPropagation()
        pick(matches[Math.min(index, matches.length - 1)])
      } else if (e.key === 'Escape') {
        e.preventDefault()
        e.stopPropagation()
        dismissed.current = trigger.from
        setTrigger(null)
      }
    }
    dom.addEventListener('keydown', onKey, true)
    return () => dom.removeEventListener('keydown', onKey, true)
  }, [editor, trigger, matches, index, pick])

  // Keep the highlighted command in view as the arrows move through a long list.
  const listRef = useRef<HTMLDivElement>(null)
  useEffect(() => {
    listRef.current
      ?.querySelector<HTMLElement>('[aria-selected="true"]')
      ?.scrollIntoView?.({ block: 'nearest' })
  }, [index])

  if (!trigger || matches.length === 0) return null

  const above = trigger.bottom + MENU_ROOM > window.innerHeight && trigger.top > MENU_ROOM
  const position = above
    ? { left: trigger.left, bottom: window.innerHeight - trigger.top + 6 }
    : { left: trigger.left, top: trigger.bottom + 6 }

  return (
    <div
      ref={listRef}
      className="wikilink-suggest slash-menu"
      style={position}
      role="listbox"
      aria-label="Insert"
    >
      {matches.map((command, i) => {
        const { Icon } = command
        return (
          <button
            key={command.name}
            type="button"
            role="option"
            aria-selected={i === index}
            className={`wikilink-suggest-item${i === index ? ' selected' : ''}`}
            onMouseMove={() => setIndex(i)}
            // Mouse-down rather than click: the editor mustn't lose the caret
            // before the command runs.
            onMouseDown={(e) => {
              e.preventDefault()
              pick(command)
            }}
          >
            <Icon size={14} />
            <span className="wikilink-suggest-title">{command.label}</span>
            {command.shorthand && (
              <kbd className="slash-menu-shorthand">{command.shorthand}</kbd>
            )}
          </button>
        )
      })}
    </div>
  )
}

import type { Editor } from '@tiptap/react'
import {
  CalendarDays,
  Link2,
  Minus,
  Paperclip,
  type LucideIcon,
} from 'lucide-react'
import {
  blockActions,
  headingActions,
  listActions,
  type FormatAction,
} from '../components/formatActions'
import { todayStr } from '../tasks/dates'

/**
 * The `/` menu: every kind of block, one keystroke from where you are typing.
 *
 * Each entry says the Markdown shorthand that does the same thing, where there
 * is one, so the menu teaches the faster route rather than replacing it.
 */
export interface SlashCommand {
  name: string
  label: string
  Icon: LucideIcon
  /** The Markdown you could type instead, shown beside the label. */
  shorthand?: string
  /** Other words it answers to. */
  keywords: string
  /** Runs once the `/query` has been removed from the note. */
  run: (editor: Editor, app: SlashContext) => void
}

/** What a command needs from outside the editor. */
export interface SlashContext {
  /** Open the file picker to attach images or files to the note. */
  pickFiles: () => void
}

const fromAction = (
  action: FormatAction,
  keywords: string,
  shorthand?: string,
): SlashCommand => ({
  name: action.name,
  // "Insert table" reads oddly in a menu that is all insertions: just "Table".
  label: action.label.replace(/^Insert (\w)/, (_, first: string) => first.toUpperCase()),
  Icon: action.Icon,
  shorthand,
  keywords,
  run: (editor) => action.run(editor),
})

const [h1, h2, h3] = headingActions
const [bullet, ordered, checklist, quote] = listActions
const [codeBlock, table] = blockActions

export const slashCommands: SlashCommand[] = [
  fromAction(h1, 'h1 title heading', '#'),
  fromAction(h2, 'h2 subtitle heading', '##'),
  fromAction(h3, 'h3 heading', '###'),
  fromAction(checklist, 'todo task check box', '[]'),
  fromAction(bullet, 'ul unordered bullet list', '-'),
  fromAction(ordered, 'ol ordered numbered list', '1.'),
  fromAction(quote, 'blockquote citation', '>'),
  fromAction(codeBlock, 'pre snippet', '```'),
  fromAction(table, 'grid rows columns'),
  {
    name: 'divider',
    label: 'Divider',
    Icon: Minus,
    shorthand: '---',
    keywords: 'hr horizontal rule line separator',
    run: (editor) => editor.chain().focus().setHorizontalRule().run(),
  },
  {
    name: 'wikilink',
    label: 'Link to a note or file',
    Icon: Link2,
    shorthand: '[[',
    keywords: 'wikilink reference page',
    // Typing the brackets opens the `[[` picker, which does the rest.
    run: (editor) => editor.chain().focus().insertContent('[[').run(),
  },
  {
    name: 'attach',
    label: 'Image or file',
    Icon: Paperclip,
    keywords: 'attach upload img picture photo screenshot pdf',
    run: (_editor, app) => app.pickFiles(),
  },
  {
    name: 'date',
    label: "Today's date",
    Icon: CalendarDays,
    keywords: 'today now day time stamp',
    run: (editor) => editor.chain().focus().insertContent(todayStr()).run(),
  },
]

/** Commands for `query`, best match first: label start, then word start, then anywhere. */
export function matchSlashCommands(query: string, commands = slashCommands): SlashCommand[] {
  const q = query.trim().toLowerCase()
  if (!q) return commands
  const scored: { c: SlashCommand; score: number; i: number }[] = []
  commands.forEach((c, i) => {
    const label = c.label.toLowerCase()
    const words = `${label} ${c.keywords}`.split(/[^a-z0-9]+/)
    let score = -1
    if (label.startsWith(q)) score = 3
    else if (words.some((w) => w.startsWith(q))) score = 2
    else if (label.includes(q) || c.keywords.includes(q)) score = 1
    if (score >= 0) scored.push({ c, score, i })
  })
  scored.sort((a, b) => b.score - a.score || a.i - b.i)
  return scored.map((s) => s.c)
}

/**
 * The `/query` being typed at the caret, if any: a slash at the start of the
 * text or after a space, then letters. A slash in the middle of a word
 * (`and/or`), a path with a space after it, or anything in code is just text.
 */
export function slashQueryAt(textBefore: string): { query: string; length: number } | null {
  const m = /(?:^|\s)\/([a-z0-9]{0,24})$/i.exec(textBefore)
  if (!m) return null
  return { query: m[1], length: m[1].length + 1 }
}

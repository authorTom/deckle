import { useEffect, useState } from 'react'

interface FileNameFieldProps {
  /** The file the name belongs to. */
  id: string
  /** Its current name: a note's title, or a file's whole name. */
  name: string
  /**
   * Persist a rename — on blur or Enter, never per keystroke. Takes the id the
   * name was typed for, so a rename can never land on whichever file happens
   * to be open by the time it commits.
   */
  onCommit: (id: string, name: string) => void
}

/**
 * The file's name, editable in place, as the last step of the breadcrumb above
 * a note or file. It sits there rather than in the header because the header
 * is the tab strip now, and a tab already shows the name; this is where you go
 * to change it.
 *
 * This is the file's name, not the note's title: the title is the h1 in the
 * document below, and the two can differ.
 */
export default function FileNameField({ id, name, onCommit }: FileNameFieldProps) {
  // Local state for instant typing. The name it started from travels with it,
  // so a commit only renames when something actually changed.
  const [draft, setDraft] = useState({ id, name, was: name })

  // Start again when the name changes underneath — a rename that dodged a
  // collision, say, or an agent renaming the file.
  useEffect(() => {
    setDraft({ id, name, was: name })
  }, [id, name])

  const commit = () => {
    if (draft.name !== draft.was) onCommit(draft.id, draft.name)
  }

  return (
    <input
      className="file-name-input"
      value={draft.name}
      // Grows with the name, so the breadcrumb reads as text rather than as a
      // box with a word in it. `field-sizing` does this where it's supported.
      size={Math.max(4, draft.name.length)}
      onChange={(e) => setDraft((d) => ({ ...d, name: e.target.value }))}
      onBlur={commit}
      onKeyDown={(e) => {
        if (e.key === 'Enter') {
          e.preventDefault()
          ;(e.target as HTMLInputElement).blur()
        }
      }}
      placeholder="Untitled"
      spellCheck={false}
      aria-label="File name"
      title="File name — the note's own heading is in the document"
    />
  )
}

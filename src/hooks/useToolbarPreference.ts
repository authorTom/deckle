import { useCallback, useState } from 'react'

const KEY = 'deckle-show-toolbar'

/**
 * Whether the fixed formatting toolbar shows above the note.
 *
 * Off by default: selecting text brings up the bubble menu, and `/` inserts
 * blocks, so the bar mostly repeats what is already a gesture away — and the
 * page is calmer without a row of icons over it. Some people want the row
 * anyway, so it is a setting rather than a removal. Phones always have it,
 * since there it sits on the keyboard and is how formatting is reached.
 */
export function useToolbarPreference() {
  const [show, setShow] = useState(() => {
    try {
      return localStorage.getItem(KEY) === 'true'
    } catch {
      return false
    }
  })

  const setShowToolbar = useCallback((next: boolean) => {
    setShow(next)
    try {
      localStorage.setItem(KEY, String(next))
    } catch {
      // Storage disabled — the choice just won't survive a reload.
    }
  }, [])

  return { showToolbar: show, setShowToolbar }
}

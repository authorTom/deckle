import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import App from './App'
// Self-hosted, so they load under the CSP's font-src 'self' and work offline.
// The faces of the Deckle website, so the two read as one product. Hanken's
// italic is a separate file; without it the browser fakes one by slanting the
// upright, which notes with emphasis would show on every page.
import '@fontsource-variable/hanken-grotesk'
import '@fontsource-variable/hanken-grotesk/wght-italic.css'
import '@fontsource/dm-mono/400.css'
import '@fontsource/dm-mono/500.css'
import './styles/theme.css'
// After theme.css: every palette here overrides the default one it defines.
import './styles/themes.css'
import './styles/global.css'
import './styles/editor.css'
import './styles/print.css'

// What Deckle 2.x's assistant left in this browser. Its settings held provider
// API keys — some lent by a server library on the promise that signing out
// would forget them — and its index held embeddings of notes. The assistant is
// gone, so nothing else would ever clear them.
try {
  for (const key of ['deckle-assistant-settings', 'deckle-queue-settings', 'deckle-height-trevor']) {
    localStorage.removeItem(key)
  }
  indexedDB.deleteDatabase('notes-vault-index')
} catch {
  // Storage blocked (a private window, say): there is nothing to clear.
}

// Installable, and opens with no network: see public/sw.js. Not in development,
// where a cached page would hide the change being worked on.
if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch((err: unknown) => {
      console.warn('[deckle] offline support unavailable:', err)
    })
  })
}

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)

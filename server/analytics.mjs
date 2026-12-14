// Optional page analytics through a Umami server (https://umami.is) that the
// person running Deckle controls.
//
// Off unless both variables are set. On, the server adds Umami's tracker
// <script> to the page it serves, and opens the page's Content-Security-Policy
// to that one origin for scripts and for the beacon the tracker sends back.
// That is a real loosening of `script-src 'self'` (see static.mjs): whoever
// controls that origin can run code in a page that reads and writes the whole
// library. Point it only at a Umami you run yourself.
//
// What Umami learns is little: Deckle never changes its URL from "/" and its
// title stays "Deckle", so a page view carries no note names. The query string
// and hash are excluded from what the tracker reports all the same.
//
// The script URL is taken whole rather than built from a host name, because
// Umami lets an operator rename the tracker (TRACKER_SCRIPT_NAME) and serve it
// under a path prefix. The tracker sends its events to the folder the script
// came from, so the same origin covers both.

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

/** Attribute-safe text for the one tag we write into the page. */
function escapeAttr(value) {
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/"/g, '&quot;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
}

/**
 * DECKLE_UMAMI_SCRIPT_URL and DECKLE_UMAMI_WEBSITE_ID, checked.
 *
 * Returns null when analytics is off. Throws on half a configuration or a
 * malformed one, so a typo stops the server with a reason instead of quietly
 * collecting nothing.
 */
export function readUmami(env) {
  const rawUrl = String(env.DECKLE_UMAMI_SCRIPT_URL ?? '').trim()
  const websiteId = String(env.DECKLE_UMAMI_WEBSITE_ID ?? '').trim()
  if (!rawUrl && !websiteId) return null
  if (!rawUrl || !websiteId) {
    throw new Error(
      'Umami analytics needs both DECKLE_UMAMI_SCRIPT_URL and DECKLE_UMAMI_WEBSITE_ID, or neither',
    )
  }

  let url
  try {
    url = new URL(rawUrl)
  } catch {
    throw new Error(
      `DECKLE_UMAMI_SCRIPT_URL must be the full address of Umami's tracker, such as https://analytics.example.com/script.js, got "${rawUrl}"`,
    )
  }
  if (url.protocol !== 'https:' && url.protocol !== 'http:') {
    throw new Error(`DECKLE_UMAMI_SCRIPT_URL must be an http(s) address, got "${rawUrl}"`)
  }
  if (url.username || url.password) {
    throw new Error('DECKLE_UMAMI_SCRIPT_URL must not contain a user name or password')
  }
  if (!UUID.test(websiteId)) {
    throw new Error(
      `DECKLE_UMAMI_WEBSITE_ID must be the website's ID from Umami's settings (a UUID), got "${websiteId}"`,
    )
  }

  const scriptUrl = url.href
  const tag =
    `<script defer src="${escapeAttr(scriptUrl)}" data-website-id="${escapeAttr(websiteId.toLowerCase())}"` +
    ' data-exclude-search="true" data-exclude-hash="true"></script>'

  return { scriptUrl, websiteId: websiteId.toLowerCase(), origin: url.origin, tag }
}

/** The page with the tracker added, in <head> when there is one. */
export function injectTag(html, tag) {
  const head = html.search(/<\/head>/i)
  if (head !== -1) return `${html.slice(0, head)}${tag}\n${html.slice(head)}`
  return `${html}${tag}\n`
}

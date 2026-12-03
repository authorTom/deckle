import { expect, test, type Page } from '@playwright/test'

const TOKEN = 'e2e-agent-token-0123456789abcdef'

/** Open the server library from the gate, as a first-time visitor would. */
async function openLibrary(page: Page) {
  await page.goto('/')
  await page.getByRole('button', { name: /On this server/ }).click()
  await expect(newNoteButton(page)).toBeVisible()
}

/** The sidebar's own; the top bar and the empty state have one too. */
const newNoteButton = (page: Page) => page.getByRole('complementary').getByRole('button', { name: 'New note', exact: true })

/**
 * Start a new note and wait until it is the one open and focused — a fresh
 * session may already have another note open, whose editor would otherwise
 * take the first keystrokes.
 */
async function newNote(page: Page) {
  await newNoteButton(page).click()
  await expect(page.getByRole('textbox', { name: 'File name' })).toHaveValue(/^Untitled/)
  const editor = page.locator('.ProseMirror').first()
  await expect(editor).toHaveText('')
  await expect(editor).toBeFocused()
  return editor
}

/** Call one of Deckle's MCP tools, as an agent would. */
async function mcp(page: Page, name: string, args: Record<string, unknown>) {
  const res = await page.request.post('/api/v1/mcp', {
    headers: { Authorization: `Bearer ${TOKEN}`, 'Content-Type': 'application/json' },
    data: { jsonrpc: '2.0', id: Date.now(), method: 'tools/call', params: { name, arguments: args } },
  })
  const body = await res.json()
  expect(body.result?.isError, body.result?.content?.[0]?.text).not.toBe(true)
  return body.result.content[0].text as string
}

async function api(page: Page, path: string) {
  const res = await page.request.get(`/api/v1${path}`, { headers: { Authorization: `Bearer ${TOKEN}` } })
  return await res.json()
}

test('a note typed in the browser is saved to the server library', async ({ page }) => {
  await openLibrary(page)
  await newNote(page)
  await page.keyboard.type('# Browser note')
  await page.keyboard.press('Enter')
  await page.keyboard.type('Written by the end-to-end test.')

  await expect
    .poll(async () => (await api(page, '/search?q=end-to-end')).results?.length ?? 0, { timeout: 10_000 })
    .toBeGreaterThan(0)
  const [hit] = (await api(page, '/search?q=end-to-end')).results
  const note = await api(page, `/notes/${hit.path.split('/').map(encodeURIComponent).join('/')}`)
  expect(note.content).toContain('# Browser note')
  expect(note.content).toContain('Written by the end-to-end test.')
})

test('selecting text shows the bubble menu, and its buttons format the selection', async ({ page }) => {
  // The fixed toolbar is off by default; this test also checks it follows the caret.
  await page.addInitScript(() => localStorage.setItem('deckle-show-toolbar', 'true'))
  await openLibrary(page)
  await newNote(page)
  await page.keyboard.type('make this bold')
  await page.keyboard.press('Shift+Home')
  const bubble = page.locator('.bubble-menu')
  await expect(bubble).toBeVisible()
  await bubble.getByRole('button', { name: /^Bold/ }).click()
  await expect(page.locator('.ProseMirror strong')).toHaveText('make this bold')
  // The toolbar follows the caret: Bold reads as on while it sits in bold text.
  await expect(page.getByRole('toolbar').getByRole('button', { name: /^Bold/ })).toHaveAttribute('aria-pressed', 'true')
})

test('the formatting toolbar is off by default, and Appearance brings it back', async ({ page }) => {
  await openLibrary(page)
  await newNote(page)
  await expect(page.getByRole('toolbar', { name: 'Formatting' })).toHaveCount(0)

  await page.getByRole('button', { name: 'More actions' }).click()
  await page.getByRole('menuitem', { name: /Appearance/ }).click()
  await page.getByRole('checkbox', { name: /Show formatting toolbar/ }).check()
  await page.keyboard.press('Escape')
  await expect(page.getByRole('toolbar', { name: 'Formatting' })).toBeVisible()
})

test('the command palette opens from the keyboard and runs a command', async ({ page }) => {
  await openLibrary(page)
  await page.keyboard.press('ControlOrMeta+k')
  const palette = page.getByRole('dialog', { name: 'Command palette' })
  await expect(palette).toBeVisible()
  await page.keyboard.type('keyboard shortcuts')
  await page.keyboard.press('Enter')
  await expect(page.getByRole('dialog', { name: /Keyboard shortcuts/i })).toBeVisible()
  await page.keyboard.press('Escape')
})

test("an agent's write appears at once, waits for review, and can be compared", async ({ page }) => {
  await openLibrary(page)

  // Live: the app hears about the write over its event stream. Polling alone
  // takes 15 seconds, so seeing it inside 5 proves the stream works.
  await mcp(page, 'write_note', {
    path: 'Agent work/Vendor report.md',
    content: '# Vendor report\n\nStatus: draft\n\nFivetran scored 9.',
    message: 'first draft',
  })
  await expect(page.getByRole('tree', { name: 'Notes' }).getByText('Agent work')).toBeVisible({ timeout: 5_000 })

  await mcp(page, 'edit_note', {
    path: 'Agent work/Vendor report.md',
    old_text: 'Status: draft',
    new_text: 'Status: final',
    message: 'ready for review',
  })

  await page.getByRole('button', { name: /^Activity/ }).click()
  const review = page.getByRole('button', { name: /^To review/ })
  await expect(review).toHaveAttribute('aria-pressed', 'true')
  await expect(review).toHaveText(/To review \(\d+\)/)

  const edited = page.locator('.activity-item', { hasText: 'ready for review' })
  await edited.getByRole('button', { name: 'Compare' }).click()
  const dialog = page.getByRole('dialog', { name: /Changes — Vendor report/ })
  await expect(dialog).toBeVisible()
  await expect(dialog.locator('.compare-line.removed')).toContainText('Status: draft')
  await expect(dialog.locator('.compare-line.added')).toContainText('Status: final')
  await page.keyboard.press('Escape')
  await expect(dialog).toBeHidden()

  await edited.getByRole('button', { name: 'Mark reviewed' }).click()
  await expect(page.locator('.activity-item', { hasText: 'ready for review' })).toHaveCount(0)

  // Reviewed is kept in the library, so it survives a reload — and another device.
  await expect
    .poll(async () => {
      const res = await page.request.get('/api/v1/files/.deckle/review.json', {
        headers: { Authorization: `Bearer ${TOKEN}` },
      })
      return res.status()
    })
    .not.toBe(404)
})

test('is installable: a manifest, icons and a service worker', async ({ page }) => {
  await page.goto('/')
  const href = await page.locator('link[rel="manifest"]').getAttribute('href')
  const manifest = await (await page.request.get(href!)).json()
  expect(manifest).toMatchObject({ name: 'Deckle', display: 'standalone', start_url: '/' })
  for (const icon of manifest.icons) {
    expect((await page.request.get(icon.src)).status(), icon.src).toBe(200)
  }
  const scope = await page.evaluate(async () => (await navigator.serviceWorker.ready).scope)
  expect(scope).toMatch(/\/$/)
})

test('the folder tree moves a note with the keyboard, no dragging needed', async ({ page }) => {
  await page.request.put('/api/v1/notes/Loose%20note.md', {
    headers: { Authorization: `Bearer ${TOKEN}` },
    data: { content: '# Loose note' },
  })
  await openLibrary(page)
  // A note left open by an earlier test is restored here, and its editor loads
  // lazily and takes focus when it arrives. Wait for that, or it can land after
  // the row is focused and the shortcut goes to the note instead.
  if (await page.getByRole('tablist', { name: 'Open notes' }).getByRole('tab').count()) {
    await expect(page.locator('.ProseMirror').first()).toBeFocused()
  }
  const tree = page.getByRole('tree', { name: 'Notes' })
  const row = tree.getByRole('treeitem', { name: /Loose note/ })
  await row.focus()
  await page.keyboard.press('Alt+KeyM')
  const dialog = page.getByRole('dialog').filter({ hasText: /Move/ })
  await expect(dialog).toBeVisible()
  await page.keyboard.type('Archive/2026')
  await dialog.getByRole('option', { name: /Archive\/2026/ }).click()
  await dialog.getByRole('button', { name: 'Move here' }).click()
  await expect
    .poll(async () => (await page.request.get('/api/v1/notes/Archive/2026/Loose%20note.md', {
      headers: { Authorization: `Bearer ${TOKEN}` },
    })).status())
    .toBe(200)
})

test('code blocks are coloured once their languages load, without counting as an edit', async ({ page }) => {
  const note = '# Snippet\n\n```js\nconst answer = 42\n```'
  await page.request.put('/api/v1/notes/Code/Snippet.md', {
    headers: { Authorization: `Bearer ${TOKEN}` },
    data: { content: note },
  })
  const languages: string[] = []
  page.on('request', (r) => {
    if (/\/assets\/languages-/.test(r.url())) languages.push(r.url())
  })
  await openLibrary(page)
  await page.getByRole('textbox', { name: 'Search notes and files' }).fill('Snippet')
  await page.getByRole('complementary').getByText('Snippet').first().click()
  await expect(page.locator('.ProseMirror pre .hljs-keyword').first()).toHaveText('const')
  expect(languages).toHaveLength(1)
  // Colouring in changed no text: nothing unsaved, nothing written.
  await expect(page.locator('.tab-dot')).toHaveCount(0)
  await page.waitForTimeout(1200)
  const saved = await api(page, '/notes/Code/Snippet.md')
  expect(saved.content).toBe(note)
})

test('the first screen does not wait for the editor', async ({ page }) => {
  const scripts: string[] = []
  page.on('request', (r) => {
    if (r.resourceType() === 'script') scripts.push(new URL(r.url()).pathname)
  })
  await page.goto('/')
  await expect(page.getByRole('button', { name: /On this server/ })).toBeVisible()
  expect(scripts.some((s) => /EditorPane-/.test(s))).toBe(false)
  expect(scripts.some((s) => /languages-/.test(s))).toBe(false)
})


test('a brief written in the app is worked by an agent over MCP, then approved', async ({ page }) => {
  await openLibrary(page)
  await mcp(page, 'create_project', { name: 'Brief trial', summary: 'End-to-end briefs' })
  // Other tests leave briefs in the shared library; this one is the most urgent, so it is taken first.

  await page.keyboard.press('ControlOrMeta+k')
  const palette = page.getByRole('dialog', { name: 'Command palette' })
  await palette.getByRole('combobox').fill('new brief')
  await page.keyboard.press('Enter')
  const dialog = page.getByRole('dialog', { name: 'New brief' })
  await expect(dialog).toBeVisible()
  // The project arrives over the live stream; the form lists it once it has.
  await expect(dialog.getByLabel('Project').locator('option', { hasText: 'Brief trial' })).toHaveCount(1)
  await dialog.getByLabel('Project').selectOption('Brief trial')
  await dialog.getByLabel('Title').fill('Price check')
  await dialog.getByLabel('Instructions').fill('Check the prices in the attached sheet.')
  await dialog.locator('input[type=file]').setInputFiles({ name: 'prices.csv', mimeType: 'text/csv', buffer: Buffer.from('item,price\nA,1') })
  await expect(dialog.getByText('prices.csv')).toBeVisible()
  await dialog.getByLabel('.docx').check()
  await dialog.getByLabel('Priority').selectOption('1')
  await dialog.getByRole('button', { name: 'Queue' }).click()
  await expect(dialog).toBeHidden()

  const card = page.locator('.brief-card', { hasText: 'Price check' })
  await expect(card).toBeVisible()
  await expect(card.locator('.brief-status')).toHaveText('Queued')

  // The agent's side.
  const claimed = await mcp(page, 'next_brief', {})
  expect(claimed).toContain('You have taken the brief "Price check"')
  expect(claimed).toContain('Context/prices.csv')
  expect(claimed).toContain('expected outputs: docx')
  const id = claimed.match(/^id: (.+)$/m)![1]
  await mcp(page, 'report_progress', { brief: id, entry: 'Reading the sheet.' })
  await expect(card.locator('.brief-status')).toHaveText('Running', { timeout: 5_000 })
  await mcp(page, 'deliver_file', { brief: id, name: 'Price check.md', content: '# Prices\n\nAll fine.' })
  await mcp(page, 'complete_brief', { brief: id, summary: 'Prices are all fine.' })

  // Live, and waiting on the person.
  await expect(card.locator('.brief-status')).toHaveText('Ready for review', { timeout: 5_000 })
  await expect(page.getByRole('tab', { name: /^Agents \d+ waiting on you$/ })).toBeVisible()
  await expect(card.getByRole('button', { name: 'Price check.md' })).toBeVisible()
  await expect(card.locator('.brief-log')).toContainText('Prices are all fine.')

  await card.getByRole('button', { name: 'Approve' }).click()
  await expect(page.locator('.brief-card', { hasText: 'Price check' })).toHaveCount(0)
  await page.getByRole('button', { name: /^Finished/ }).click()
  await expect(page.locator('.brief-card', { hasText: 'Price check' }).locator('.brief-status')).toHaveText('Done')

  const detail = await api(page, `/briefs/detail?id=${encodeURIComponent(id)}`)
  expect(detail.status).toBe('done')
  expect(detail.runLog).toContain('· you — **Approved.**')
})

test('typing / offers every kind of block, and a pick replaces the slash', async ({ page }) => {
  await openLibrary(page)
  const editor = await newNote(page)
  await page.keyboard.type('/')
  const menu = page.getByRole('listbox', { name: 'Insert' })
  await expect(menu).toBeVisible()
  await expect(menu.getByRole('option', { name: /Checklist/ })).toBeVisible()
  await page.keyboard.type('tab')
  await expect(menu.getByRole('option').first()).toContainText('Table')
  await page.keyboard.press('Enter')
  await expect(menu).toHaveCount(0)
  await expect(editor.locator('table')).toBeVisible()
  await expect(editor).not.toContainText('/tab')

  // A slash in a word, or one Escape was pressed on, is only a character.
  await page.keyboard.press('ControlOrMeta+End')
  await page.keyboard.press('Enter')
  await page.keyboard.type('and/or')
  await expect(menu).toHaveCount(0)
  await page.keyboard.type(' /')
  await expect(menu).toBeVisible()
  await page.keyboard.press('Escape')
  await expect(menu).toHaveCount(0)
  await page.keyboard.type('x')
  await expect(menu).toHaveCount(0)
  await expect(editor).toContainText('and/or /x')
})

test('a pasted screenshot is saved beside the note and shown in it', async ({ page }) => {
  await openLibrary(page)
  const editor = await newNote(page)
  await page.keyboard.type('# Pasted shot')
  await page.keyboard.press('Enter')
  // One red pixel, as the clipboard hands over a screenshot: image.png.
  await editor.evaluate((el) => {
    const bytes = Uint8Array.from(
      atob('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg=='),
      (c) => c.charCodeAt(0),
    )
    const data = new DataTransfer()
    data.items.add(new File([bytes], 'image.png', { type: 'image/png' }))
    el.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }))
  })
  const img = editor.locator('img.note-image')
  await expect(img).toBeVisible()
  await expect(img).not.toHaveClass(/missing/)
  await expect(img).toHaveJSProperty('complete', true)
  expect(await img.evaluate((el: HTMLImageElement) => el.naturalWidth)).toBe(1)

  const files = await api(page, '/files?folder=Attachments&kind=file')
  const saved = (files.files ?? files.items ?? files.results ?? []).map((f: { path: string }) => f.path)
  expect(saved.some((p: string) => /^Attachments\/Pasted image \d{4}-\d\d-\d\d \d{6}\.png$/.test(p))).toBe(true)

  // And the note points at it, relative to itself.
  // (The search finds the picture too, by its name — the note is the .md.)
  const findNote = async () =>
    ((await api(page, '/search?q=Pasted+shot')).results ?? []).find((r: { path: string }) => r.path.endsWith('.md'))
  await expect.poll(async () => (await findNote())?.path ?? '', { timeout: 10_000 }).not.toBe('')
  const hit = await findNote()
  const note = await api(page, `/notes/${hit.path.split('/').map(encodeURIComponent).join('/')}`)
  expect(note.content).toMatch(/!\[Pasted image [^\]]*\]\(Attachments\/Pasted%20image%20[^)]*\.png\)/)
})

test('a dropped file is saved beside the note and linked from it', async ({ page }) => {
  await openLibrary(page)
  const editor = await newNote(page)
  await page.keyboard.type('Dropped here: ')
  await editor.evaluate((el) => {
    const data = new DataTransfer()
    data.items.add(new File(['%PDF-1.4 test'], 'Drop test.pdf', { type: 'application/pdf' }))
    const box = el.getBoundingClientRect()
    el.dispatchEvent(
      new DragEvent('drop', {
        dataTransfer: data,
        clientX: box.left + 200,
        clientY: box.top + 10,
        bubbles: true,
        cancelable: true,
      }),
    )
  })
  const link = editor.locator('[data-wikilink="Attachments/Drop test.pdf"]')
  await expect(link).toBeVisible()
  await expect(link).not.toHaveClass(/broken/)
})

test('a new note and today’s note are a shortcut away from anywhere', async ({ page }) => {
  await openLibrary(page)
  // From outside the editor: the palette's search field has focus, then closes.
  await page.keyboard.press('ControlOrMeta+Alt+KeyN')
  await expect(page.getByRole('textbox', { name: 'File name' })).toHaveValue(/^Untitled/)
  await expect(page.locator('.ProseMirror').first()).toBeFocused()

  await page.keyboard.press('ControlOrMeta+Shift+KeyD')
  const today = await page.evaluate(() => {
    const d = new Date()
    const p = (n: number) => `${n}`.padStart(2, '0')
    return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`
  })
  await expect(page.getByRole('textbox', { name: 'File name' })).toHaveValue(today)
  const editor = page.locator('.ProseMirror').first()
  await expect(editor.locator('h1')).toContainText(/\d{4}$/)
  await editor.click()
  await page.keyboard.press('ControlOrMeta+End')
  await page.keyboard.type('Morning entry.')

  // Asking again opens the same note, with what was written still there.
  await expect
    .poll(async () => (await api(page, `/notes/Journal/${today}.md`)).content ?? '', { timeout: 10_000 })
    .toContain('Morning entry.')
  await page.keyboard.press('ControlOrMeta+Alt+KeyN')
  await page.keyboard.press('ControlOrMeta+Shift+KeyD')
  await expect(page.getByRole('textbox', { name: 'File name' })).toHaveValue(today)
  await expect(page.locator('.ProseMirror').first()).toContainText('Morning entry.')
})

test.describe('on a phone', () => {
  test.use({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true })

  test('the tab bar reaches every section, and back returns to the note', async ({ page }) => {
    await page.goto('/')
    await page.getByRole('button', { name: /On this server/ }).click()
    const bar = page.getByRole('navigation', { name: 'Sections' })
    await expect(bar).toBeVisible()

    await bar.getByRole('button', { name: /^Files/ }).click()
    await expect(page.getByRole('textbox', { name: 'Search notes and files' })).toBeInViewport()
    await expect(bar.getByRole('button', { name: /^Files/ })).toHaveAttribute('aria-current', 'page')

    for (const section of ['Projects', 'Agents', 'Tasks']) {
      await bar.getByRole('button', { name: new RegExp(`^${section}`) }).click()
      await expect(page.getByRole('tab', { name: new RegExp(`^${section}`), selected: true })).toBeVisible()
    }

    // The system back gesture leaves the section rather than the app.
    await page.goBack()
    await expect(bar.getByRole('button', { name: /^Note/ })).toHaveAttribute('aria-current', 'page')
    await expect(page.getByRole('textbox', { name: 'File name' })).toBeInViewport()
  })
})

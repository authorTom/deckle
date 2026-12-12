// Retakes every README screenshot:
//
//   npm run build && node docs/screenshots/capture.mjs
//
// It builds a throwaway demo library (make-demo-library.mjs), serves dist/ with
// the real server, and drives the Chrome already on your machine (CHROME_PATH
// overrides where that is). The writing shots come first; then agent-work.mjs
// plays an agent over MCP, and the agent shots follow. An optional argument
// writes the images somewhere other than this folder.
//
// The *server library* backend is used on purpose: the disk backend needs a
// folder picker, a native dialog no script can drive.

import { execFile } from 'node:child_process'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { promisify } from 'node:util'
import { chromium } from '@playwright/test'
import { createApp } from '../../server/app.mjs'
import { seedAgentWork } from './agent-work.mjs'

const here = path.dirname(fileURLToPath(import.meta.url))
const outDir = path.resolve(process.argv[2] || here)
const PORT = 8099
const base = `http://127.0.0.1:${PORT}`
const tokens = { hermes: 'screenshots-hermes-0123456789', claude: 'screenshots-claude-0123456789' }

// Captured at 2x, which keeps the images crisp on high-DPI screens.
const VIEWPORT = { width: 1360, height: 950 }

// ---- A throwaway library, and the real server over it -----------------------

const library = await fs.mkdtemp(path.join(os.tmpdir(), 'deckle-shots-'))
await promisify(execFile)(process.execPath, [path.join(here, 'make-demo-library.mjs'), library])
const app = createApp({
  DECKLE_SERVER_LIBRARY: 'true',
  DECKLE_LIBRARY_DIR: library,
  DECKLE_PUBLIC_DIR: path.resolve(here, '../../dist'),
  DECKLE_API_TOKENS: `hermes:rw:${tokens.hermes},claude-code:rw:${tokens.claude}`,
  PORT: String(PORT),
})
await app.init()
await new Promise((resolve, reject) => {
  app.server.once('error', reject)
  app.server.listen(PORT, '127.0.0.1', resolve)
})

const browser = await chromium.launch(
  process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : { channel: 'chrome' },
)

/** A fresh browser profile with the server library open. */
async function open(theme) {
  const context = await browser.newContext({
    viewport: VIEWPORT,
    deviceScaleFactor: 2,
    colorScheme: theme,
    reducedMotion: 'reduce',
  })
  const page = await context.newPage()
  // Not networkidle: the app holds a live-updates stream open.
  await page.goto(base)
  await page.getByRole('button', { name: /On this server/ }).click()
  await treeRow(page, 'Welcome').waitFor()
  return page
}

const treeRow = (page, label) => page.locator('.tree-label').getByText(label, { exact: true }).first()
const section = (page, name) => page.getByRole('tab', { name }).first().click()

/** Open a folder unless `child` already shows; clicking an open one would shut it. */
async function reveal(page, folder, child) {
  if (await treeRow(page, child).count()) return
  await treeRow(page, folder).click()
  await treeRow(page, child).waitFor()
}

/** Show the agent's project with its Briefs folder shut, so its files fit on screen. */
async function openProject(page) {
  await reveal(page, 'Projects', 'Home energy upgrade')
  await reveal(page, 'Home energy upgrade', 'Findings')
  if (await treeRow(page, 'Brief').count()) await treeRow(page, 'Briefs').click()
}

/** Close a tab the app opened by itself: the first note in the library. */
async function closeTab(page, name) {
  const close = page.locator(`[title="Close ${name}"]`)
  if (await close.count()) await close.first().click({ force: true })
}

async function openNotes(page, ...labels) {
  for (const label of labels) {
    await treeRow(page, label).click()
    await page.waitForTimeout(400)
  }
}

async function command(page, name) {
  await page.keyboard.press('ControlOrMeta+k')
  await page.getByRole('dialog', { name: 'Command palette' }).getByRole('combobox').fill(name)
  await page.keyboard.press('Enter')
}

async function shot(page, name) {
  // Park the cursor off every control: rows and buttons reveal hover controls.
  await page.mouse.move(VIEWPORT.width - 4, VIEWPORT.height - 4)
  await page.evaluate(() => {
    if (!document.querySelector('[role="dialog"]')) document.activeElement?.blur()
  })
  await page.waitForTimeout(900)
  await page.screenshot({ path: path.join(outDir, `${name}.png`) })
  console.log(`  ✓ ${name}.png`)
}

try {
  // ---- Writing, tasks and bookmarks -----------------------------------------

  let page = await open('light')
  await reveal(page, 'Projects', 'Product launch plan')
  await reveal(page, 'Reading', 'Atomic Habits')
  // Opened in this order, Welcome ends up active with the others behind it.
  await openNotes(page, 'Product launch plan', 'Atomic Habits', 'Welcome')
  await page.locator('.backlinks-head').first().waitFor()
  await shot(page, 'editor')

  await section(page, 'Tasks')
  await page.locator('button', { hasText: 'Upcoming' }).first().click()
  await shot(page, 'tasks')

  // The first bookmark is expanded so its comment box shows.
  await section(page, 'Saved')
  await page.locator('.bm-title').first().click()
  await shot(page, 'bookmarks')
  await page.context().close()

  page = await open('dark')
  await openNotes(page, 'Welcome')
  await page.keyboard.press('ControlOrMeta+k')
  await page.getByRole('dialog', { name: 'Command palette' }).waitFor()
  await shot(page, 'palette')
  await page.context().close()

  // ---- An agent's work ------------------------------------------------------

  await seedAgentWork({ base, tokens, browser })

  page = await open('light')
  await openProject(page)
  await openNotes(page, 'Quotes.xlsx')
  await closeTab(page, 'Brief')
  await page.getByText('Harbour Renewables').first().waitFor()
  await shot(page, 'files')

  await openNotes(page, 'Findings')
  await section(page, 'Agents')
  await page.locator('.brief-card').first().waitFor()
  await shot(page, 'agents')

  await command(page, 'Projects')
  await page.getByLabel('Status of Home energy upgrade').waitFor()
  await shot(page, 'projects')
  await page.context().close()

  page = await open('dark')
  await openProject(page)
  await openNotes(page, 'Findings')
  await closeTab(page, 'Brief')
  await section(page, 'Activity')
  await page.locator('.activity-item').first().waitFor()
  await shot(page, 'activity')
} finally {
  await browser.close()
  app.closeStreams()
  app.server.closeAllConnections()
  app.server.close()
  await fs.rm(library, { recursive: true, force: true })
}

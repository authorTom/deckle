// Plays the agent for the README screenshots: a project with notes and real
// files, and briefs at every stage, all made through /api/v1/mcp exactly as an
// agent would make them. capture.mjs runs it; the work and figures are invented.

import { zipOf } from '../../test/helpers/office.mjs'

const PROJECT = 'Home energy upgrade'

const QUOTES = [
  ['Supplier', 'Quote (£)', 'Grant (£)', 'Net cost (£)', 'Warranty (yrs)', 'Score'],
  ['Northfield Heating', 12400, 7500, 4900, 7, 82],
  ['Greenway Homes', 11850, 7500, 4350, 5, 74],
  ['Harbour Renewables', 13900, 7500, 6400, 10, 88],
  ['Bright & Sons', 10950, 7500, 3450, 2, 61],
]
const RUNNING = [
  ['Month', 'Gas now (£)', 'Heat pump (£)'],
  ['January', 212, 168],
  ['February', 188, 151],
  ['March', 149, 117],
]

const xml = (v) => String(v).replace(/&/g, '&amp;').replace(/</g, '&lt;')

function sheet(rows) {
  const cell = (v, c, r) => {
    const ref = `${String.fromCharCode(65 + c)}${r + 1}`
    return typeof v === 'number'
      ? `<c r="${ref}"><v>${v}</v></c>`
      : `<c r="${ref}" t="inlineStr"><is><t>${xml(v)}</t></is></c>`
  }
  const body = rows.map((row, r) => `<row r="${r + 1}">${row.map((v, c) => cell(v, c, r)).join('')}</row>`)
  return `<worksheet><sheetData>${body.join('')}</sheetData></worksheet>`
}

const workbook = () =>
  zipOf({
    'xl/workbook.xml':
      '<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Quotes" sheetId="1" r:id="rId1"/><sheet name="Running costs" sheetId="2" r:id="rId2"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
      '<Relationships><Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="worksheet" Target="worksheets/sheet2.xml"/></Relationships>',
    'xl/worksheets/sheet1.xml': sheet(QUOTES),
    'xl/worksheets/sheet2.xml': sheet(RUNNING),
  })

/** A bar chart of the net costs, drawn by the browser so no chart library is needed. */
async function chart(browser) {
  const page = await browser.newPage({ viewport: { width: 760, height: 330 }, deviceScaleFactor: 2 })
  const rows = QUOTES.slice(1)
    .map(
      ([name, , , net]) =>
        `<div class="r"><span>${xml(name)}</span><i style="width:${net / 14}px"></i><b>£${net.toLocaleString('en-GB')}</b></div>`,
    )
    .join('')
  await page.setContent(`<style>
    body{margin:0;padding:26px 30px;font:16px -apple-system,sans-serif;color:#0a2540;background:#fff}
    h1{font-size:18px;margin:0 0 20px}.r{display:flex;align-items:center;height:56px;gap:12px}
    span{width:160px}i{height:28px;background:#635bff;border-radius:4px}</style>
    <h1>Net cost after the grant</h1>${rows}`)
  const png = await page.screenshot()
  await page.close()
  return png
}

async function report(browser) {
  const page = await browser.newPage()
  await page.setContent(`<style>body{font:15px/1.6 Georgia,serif;margin:56px;color:#1a1a1a}h1{font-size:30px}</style>
    <h1>Heat pump quotes: recommendation</h1>
    <p>Four suppliers quoted for the same 8 kW system. Harbour Renewables scores highest, on its ten-year warranty.</p>
    <h2>Next step</h2><p>Book the site survey and confirm the radiator sizes.</p>`)
  const pdf = await page.pdf({ format: 'A4' })
  await page.close()
  return pdf
}

/** Fill the library at `base` as two agents, named by the tokens they hold. */
export async function seedAgentWork({ base, tokens, browser }) {
  const as = (token) => async (name, args = {}) => {
    const res = await fetch(`${base}/api/v1/mcp`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: args } }),
    })
    const { result, error } = await res.json()
    if (error || result.isError) throw new Error(`${name}: ${error?.message ?? result.content[0].text}`)
    return result.content[0].text
  }
  const hermes = as(tokens.hermes)
  const claude = as(tokens.claude)
  const take = async (agent) => (await agent('next_brief')).match(/^id: (.+)$/m)[1]
  const base64 = (bytes) => ({ content: Buffer.from(bytes).toString('base64'), encoding: 'base64' })
  const inProject = (file) => `Projects/${PROJECT}/${file}`

  await hermes('create_project', {
    name: PROJECT,
    summary: 'Compare heat pump quotes, check the grant, and choose an installer.',
    tags: ['home', 'research'],
  })
  await hermes('create_project', {
    name: 'Newsletter archive',
    summary: 'Tidy three years of newsletters into one searchable folder.',
    tags: ['writing'],
    status: 'done',
  })

  await hermes('save_file', {
    path: inProject('Net cost.png'),
    ...base64(await chart(browser)),
    message: 'Chart for the findings',
  })
  await hermes('save_file', {
    path: inProject('Quotes.xlsx'),
    ...base64(await workbook()),
    message: 'All four quotes, scored on cost and warranty',
  })
  await hermes('write_note', {
    path: inProject('Findings.md'),
    content: `---
source: supplier quotes
confidence: high
tags: [heating, quotes]
---
# Findings

**Harbour Renewables** scores highest, though it is not the cheapest. The ten-year warranty makes the difference.

![Net cost after the grant](Net%20cost.png)

## Next

- Book the site survey
- Check the scoring in [[Quotes.xlsx]]
`,
    message: 'Compared all four quotes',
  })

  // One brief at each stage a person would see. Each is taken before the next
  // is queued, so next_brief always hands over the one meant.
  await hermes('create_brief', {
    project: PROJECT,
    title: 'Compare the heat pump quotes',
    instructions: 'Score the four quotes on cost and warranty, then recommend one.',
    agent: 'hermes',
    priority: 2,
    outputs: ['pdf', 'xlsx'],
  })
  const compare = await take(hermes)
  await hermes('deliver_file', {
    brief: compare,
    name: 'Recommendation.pdf',
    ...base64(await report(browser)),
    message: 'One-page recommendation',
  })
  await hermes('deliver_file', {
    brief: compare,
    name: 'Quotes.xlsx',
    ...base64(await workbook()),
    message: 'The scoring behind it',
  })
  await hermes('complete_brief', {
    brief: compare,
    summary: 'Recommended Harbour Renewables: the longest warranty, and the best overall score.',
  })

  await hermes('create_brief', {
    project: PROJECT,
    title: 'Check the grant rules',
    instructions: 'Confirm we qualify, and list the paperwork.',
    agent: 'hermes',
    priority: 1,
  })
  await hermes('ask_user', {
    brief: await take(hermes),
    question: 'Is the loft insulated to the current standard? The grant depends on it.',
  })

  await hermes('create_brief', {
    project: PROJECT,
    title: 'Draft questions for the site survey',
    instructions: 'A one-page checklist to take to the survey.',
    agent: 'claude-code',
    outputs: ['docx'],
  })
  await claude('report_progress', {
    brief: await take(claude),
    entry: 'Read the findings; drafting the radiator questions',
  })

  await hermes('create_brief', {
    project: PROJECT,
    title: 'Monthly energy summary',
    instructions: 'Summarise usage and cost from the meter readings.',
    repeat: 'monthly',
    outputs: ['xlsx'],
  })

  await hermes('log_progress', {
    project: PROJECT,
    entry: 'Scored all four quotes and wrote up [[Findings]]. Next: the site survey.',
  })
  await hermes('edit_note', {
    path: inProject('Findings.md'),
    old_text: '- Book the site survey',
    new_text: '- Book the site survey, before the quote expires',
    message: 'Added the deadline',
  })
}

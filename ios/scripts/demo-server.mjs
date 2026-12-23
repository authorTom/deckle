// A Deckle server for the app's UI tests, over a throwaway demo library with
// some agents' work in it. It can be taken offline and brought back, which is
// how the tests check that the app keeps working in between.
//
//   node ios/scripts/demo-server.mjs [port]
//
// Controls, on the next port up: /offline, /online and /read?path=…

import { execFile } from 'node:child_process'
import fs from 'node:fs/promises'
import http from 'node:http'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { promisify } from 'node:util'
import { seedAgentWork } from '../../docs/screenshots/agent-work.mjs'
import { createApp } from '../../server/app.mjs'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..')
const port = Number(process.argv[2] || 8095)
const tokens = { hermes: 'demo-hermes-0123456789abcdef', claude: 'demo-claude-0123456789abcdef' }

const library = await fs.mkdtemp(path.join(os.tmpdir(), 'deckle-demo-'))
await promisify(execFile)(process.execPath, [path.join(root, 'docs/screenshots/make-demo-library.mjs'), library])

const app = createApp({
  DECKLE_SERVER_LIBRARY: 'true',
  DECKLE_LIBRARY_DIR: library,
  DECKLE_LIBRARY_NAME: 'My library',
  DECKLE_PASSWORD: 'demo-password',
  DECKLE_API_TOKENS: `hermes:rw:${tokens.hermes},claude-code:rw:${tokens.claude}`,
  PORT: String(port),
})
await app.init()
const listen = () => new Promise((resolve) => app.server.listen(port, '127.0.0.1', resolve))
await listen()

// The README screenshots draw their chart and report in a browser. Any picture
// and any one-page PDF will do here.
const pdf = `%PDF-1.4
1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj
3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Resources<</Font<</F1 5 0 R>>>>/Contents 4 0 R>>endobj
4 0 obj<</Length 73>>stream
BT /F1 24 Tf 60 740 Td (Heat pump quotes: recommendation) Tj ET       
endstream endobj
5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Times-Roman>>endobj
trailer<</Root 1 0 R>>
`
await seedAgentWork({
  base: `http://127.0.0.1:${port}`,
  tokens,
  browser: {
    newPage: async () => ({
      setContent: async () => {},
      close: async () => {},
      screenshot: () => fs.readFile(path.join(root, 'docs/screenshots/files.png')),
      pdf: async () => Buffer.from(pdf),
    }),
  },
})

http
  .createServer(async (req, res) => {
    const url = new URL(req.url, 'http://localhost')
    if (url.pathname === '/offline' && app.server.listening) {
      app.closeStreams()
      const closed = new Promise((resolve) => app.server.close(resolve))
      app.server.closeAllConnections()
      await closed
    } else if (url.pathname === '/online' && !app.server.listening) {
      await listen()
    } else if (url.pathname === '/read') {
      const text = await fs.readFile(path.join(library, url.searchParams.get('path')), 'utf8').catch(() => null)
      res.writeHead(text === null ? 404 : 200).end(text ?? '')
      return
    }
    res.end('ok')
  })
  .listen(port + 1, '127.0.0.1', () => console.log(`Demo library on http://127.0.0.1:${port} (password: demo-password)`))

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => fs.rm(library, { recursive: true, force: true }).finally(() => process.exit(0)))
}

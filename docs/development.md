# Development

[← Back to the README](../README.md)

## Running it

You need Node 22 (the version in `.nvmrc`, and the one the image builds with).

```bash
npm install
npm run dev      # http://localhost:5173
npm run build    # type-check + production build to dist/
npm run preview  # preview the production build
```

On first run in a Chromium browser, click **Open folder** and choose a folder to
use as your library — Deckle remembers it for next time (you may be asked to re-grant
access on return). In Safari or Firefox, click **Get started** to create the
private in-browser library.

There is also a containerised dev server, if you would rather not install Node:

```bash
docker compose --profile dev up dev   # → http://localhost:5173
```

That profile runs Vite alone, so the server library isn't reachable from it and
Deckle offers only the local backends. To develop against the server library with hot
reload, run the API server next to Vite instead — `npm run dev` proxies `/api`
to `http://127.0.0.1:8080` (override with `DECKLE_API_TARGET`):

```bash
DECKLE_SERVER_LIBRARY=true DECKLE_LIBRARY_DIR=./library node server/index.mjs &
npm run dev                           # → http://localhost:5173
```

To run the tests — the server through its real HTTP handler, the API and MCP
server, every storage path, file previews and autosave:

```bash
npm test                              # once, as CI runs it
npm run test:watch                    # re-run on change
```

The browser tests build the app, start the real server with a throwaway
server library, and drive it in your installed Chrome — writing notes, an
agent's change arriving live, the review queue, the bubble menu, keyboard
moves, and an axe accessibility scan of the main screens in light and dark:

```bash
npm run test:e2e
```

## Screenshots

The README's images come from a script, so they can be retaken whenever the app
changes. It builds a demo library, plays an agent over MCP, and drives your
installed Chrome:

```bash
npm run build && node docs/screenshots/capture.mjs
```

The `ios-*.png` images are of the iPhone app. `ios/scripts/test-app.sh` takes them
on a Mac and leaves them in `ios/build/screenshots`. Copy the ones the README uses
into `docs/screenshots`, resized to 804 pixels wide.

## How it is built

React · TypeScript · Vite · TipTap + tiptap-markdown (editor) · lucide-react
(icons). No AI SDK: Deckle calls no model.

The library — a folder on disk, OPFS, or the server — is the source of truth for
notes and files; IndexedDB only remembers your chosen folder.
All three backends sit behind the browser's `FileSystemDirectoryHandle`
interface, so the rest of the app doesn't know or care which one is in use: the
server library is an adapter ([`src/fs/remote.ts`](../src/fs/remote.ts)) that
implements that same interface over HTTP.

The container's server ([`server/`](../server/)) is plain Node with **no
dependencies** — only built-in modules — so there is nothing to audit or patch
beyond Node itself.

```
server/                  # Container runtime (Node built-ins only, no deps)
  index.mjs              # Entry point: boot, listen, graceful shutdown
  app.mjs                # The HTTP app: configuration, routing, error handling
  library-api.mjs        # Server library file API (tree/read/write/move/delete)
  library-store.mjs      # Library semantics server-side: trash, history, tasks…
  auth.mjs               # Optional password gate + signed session cookies
  api.mjs                # /api/v1 REST API for agents and scripts
  mcp.mjs                # /api/v1/mcp — the MCP server, over the same library
  activity.mjs           # The activity log (.deckle/activity.jsonl)
  projects.mjs           # Projects: Projects/<name>/Overview.md and Log.md
  extract.mjs            # Text out of Word, Excel, PowerPoint, CSV… for search
  unzip.mjs              # Just enough ZIP reading for office documents
  frontmatter.mjs        # YAML front matter, read and edited line by line
  mime.mjs               # Content types for file downloads
  briefs.mjs             # Briefs: the work queue agents pull from
  hosts.mjs              # Which host names a passwordless library answers to
  extract-worker.mjs     # Runs extraction in a worker, with limits
  planner.mjs            # Tasks and bookmarks, for the API and MCP
  version.mjs            # The running version
  api-auth.mjs           # Bearer tokens for the API, with read-only scopes
  throttle.mjs           # Failed-attempt throttling, and trusted-proxy client addresses
  dates.mjs              # Recurring-task dates, mirroring src/tasks/dates.ts
  openapi.mjs            # The API's self-served OpenAPI 3.1 description
  search.mjs             # BM25 ranking over notes and documents
  zip.mjs                # Streaming ZIP writer behind GET /api/v1/export
  paths.mjs              # Library path validation (traversal + symlink escapes)
  legacy-env.mjs         # Honours the pre-rename NIB_* configuration names
  static.mjs             # Serves the built SPA: caching, gzip, security headers

src/
  App.tsx                # Layout, theme, focus mode, modals, command palette
  fs/                    # Library backends: disk, OPFS, remote; version history
  fs/appData.ts          # The hidden .deckle folder, and reading its old name
  db/notes.ts            # IndexedDB store for the chosen folder handle
  activity/              # Reading and polling the activity log
  briefs/                # Briefs, from the app's side
  projects/              # Projects, from the app's side
  tasks/                 # Task state and persistence (.deckle/tasks.json)
  bookmarks/             # Bookmark state and persistence (.deckle/bookmarks.json)
  hooks/                 # Theme, notes tree, autosave, move, search, history
  components/            # Sidebar, editor, file viewer, palette, panels, modals
  themes/                # The colour palettes
  editor/                # TipTap extensions: / menu, wikilinks, tables, library images
  lib/                   # Export and import; ZIP; office previews; front matter
  styles/                # theme / global / editor / print CSS

ios/                     # The iPhone and iPad app: see docs/ios.md
  DeckleKit/             # Its library, offline store and sync, tested on their own
  Deckle/                # The SwiftUI app
  DeckleUITests/         # Drives the app in a simulator against a real server

integrations/hermes/     # Connecting Hermes: setup, a skill, and deckle_push.py

test/                    # npm test (Vitest)
  server/                # The server through its real HTTP handler: auth, API, MCP, storage
  e2e/                   # Browser tests (npm run test:e2e)
  client/                # Library, storage, previews, hooks and autosave
  helpers/               # An in-memory File System Access API, a test server, office files
```

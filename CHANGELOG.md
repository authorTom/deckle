# Changelog

What changed in each release, written for someone deciding whether to upgrade.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); Deckle
follows [Semantic Versioning](https://semver.org/) — see
[Versioning](docs/upgrading.md#versioning) for what a major, minor and patch bump mean
here.

## [Unreleased]

### Added

- **A native app for iPhone and iPad.** It keeps your server library on the
  device, works with no connection and syncs later, with notes, files, tasks,
  briefs, activity, bookmarks and search. You build it yourself with Xcode. See
  [iPhone and iPad app](docs/ios.md).

### Changed

- **Changes made on one device show on the others straight away.** A server
  library now tells every open copy of Deckle when something is saved, moved or
  deleted, not only when an agent did it.

### Fixed

- **An open tab no longer undoes tasks and bookmarks added elsewhere.** Saving
  used to write out the whole list as that tab last knew it, which dropped
  anything an agent or another device had added since. Changes are now combined.

## [4.1.0] — 2026-12-22

The look of the Deckle website comes to the app, and page views can be counted
with Umami. Nothing to do when upgrading from 4.0.

### Added

- **Page analytics with Umami.** Set `DECKLE_UMAMI_SCRIPT_URL` and
  `DECKLE_UMAMI_WEBSITE_ID` and Deckle reports page views to a
  [Umami](https://umami.is) server you run. The page's security policy opens to
  that one server only when both are set, and Umami never sees which note is
  open. See [Analytics](docs/configuration.md#analytics).

### Changed

- **The look of the Deckle website, in the app.** Text is set in Hanken Grotesk
  and code in DM Mono. The default palette is the site's navy ink, indigo and
  lilac, with a lilac sidebar, rounder sheets, pill-shaped tabs, aqua quotes,
  dark code blocks and an amber box where an agent is waiting for your answer.
  The screen that asks where your notes should live opens on a field of indigo
  with a deckled paper edge. Section labels are no longer in capitals. The other
  palettes keep their colours and take the new shapes and type. Nothing moved,
  and no setting changes.

### Fixed

- **Printing from a palette other than Deckle** now uses the plain black on white
  it was meant to, and code prints dark on light in every palette.
- **Table rows in a note** no longer carry an empty line's worth of extra height.

## [4.0.0] — 2026-12-12

Security fixes from an audit of 3.0, briefs and a review queue for working with
an agent, and a new look. It is a major because some setups need a new setting:
**read [Upgrading from 3.x](docs/upgrading.md#upgrading-from-3x)** if you run
the server library without a password and reach it by a host name.

### Added

- **Type `/` to insert anything.** At the start of a line or after a space,
  `/` opens a menu of headings, lists, a checklist, a quote, a code block, a
  table, a divider, a link to a note, an image or file, and today's date —
  filter it by typing, pick with `Enter`. Each entry shows its Markdown
  shorthand. A slash inside a word (`and/or`) is left alone, and `Esc` keeps
  the slash as typed.
- **Paste or drop images and files into a note.** They are saved beside the
  note in an `Attachments` folder and appear in it — images in place, other
  files as a `[[link]]` — through an ordinary relative link, so the note reads
  the same in any other editor. A pasted screenshot is named for when it was
  pasted (`Pasted image 2026-12-03 170509.png`); a name already taken gets a
  number rather than replacing anything. Text copied from a spreadsheet or
  word processor still pastes as text.
- **Today's note, and a new note from anywhere.** `Ctrl`/`Cmd`+`Shift`+`D` (or
  *Open today's note* in the palette) opens `Journal/YYYY-MM-DD.md`, made with
  the day as its heading the first time. `Ctrl`/`Cmd`+`Alt`+`N` starts a new
  note without first finding the note list.
- **A Today card in the sidebar.** How far through today's tasks you are, as a
  segmented bar, with the next one to do. Click it to open Tasks on Today. It
  counts what the Today view counts, and hides when nothing is due.
- **"Show formatting toolbar" in Appearance.** The fixed formatting row above
  a note is now off by default: selecting text brings up formatting, and every
  format (headings, tables, code blocks) is in the command palette. Turn the
  row back on here. Phones always have it, on the keyboard.
- **A week strip in Upcoming.** Seven days as large buttons, today filled and
  days with tasks marked. The month grid is still a click away, under *Month*.
- **Briefs: a work queue for agents.** A new **Agents** tab in the left panel
  (and `Cmd`/`Ctrl`+`K` → *New brief for an agent*) to hand an agent a piece
  of work: instructions, files to work from (dropped in; folders and ZIPs
  unpacked), the file types you want back, and optionally the agent, a
  priority, a due date, a date not to start before and a repeat — with
  starting points for a research report, a slide deck, a spreadsheet analysis
  and a document. Deckle still runs nothing: an agent takes work with the new
  MCP tool `next_brief`, then `report_progress`, `ask_user`, `deliver_file`
  and `complete_brief`. Briefs are grouped by what they need — your answer or
  review first — with each agent's latest progress line live on its card.
  **Approve** a delivered brief, **Request changes** with a comment (it goes
  back to the agent with it), answer a question, cancel, or run one again.
  The tab counts briefs waiting on you and lists every agent with when it last
  checked for work. A brief is a folder of plain files —
  `Projects/<project>/Briefs/<date> <title>/` with `Brief.md` (front matter is
  the state), `Context/`, `Output/` and `Run.md` — and
  `Projects/<project>/Context/` is offered with every brief in the project.
  Repeating briefs deliver each run into `Output/<date>/`.
- **Claims that can't get stuck.** A brief an agent stops reporting on goes
  back in the queue after `DECKLE_BRIEF_LEASE_MINUTES` (30). Who holds what is
  kept in `.deckle/runs.json`, beside tasks and bookmarks, so a progress report
  doesn't add a version to `Brief.md`'s history.
- **More for agents.** `create_brief` (queue work for another agent, or split
  a job), `list_briefs`, and `get_project_context` — a project's overview,
  latest log, open briefs and recent files in one call. REST has the same:
  `/briefs`, `/briefs/detail`, `/briefs/claim`, `/briefs/progress`,
  `/briefs/ask`, `/briefs/complete`, `PUT /briefs/output` and `/agents`, in the
  OpenAPI document.
- **Hermes kit.** The skill (1.1.0) teaches Hermes to work a brief from a cold
  start. `deckle_push.py --brief` delivers large files and folders into a
  brief, and the new `deckle_pull.py` downloads a brief's context — PDFs,
  templates and images included — to work on locally. The guide shows the
  scheduled job that checks for work, and connecting Claude Code alongside.
- **A review queue for agent work.** The Activity feed opens on **To review**:
  every note and file an agent saved or changed that you haven't marked
  reviewed, newest first. Mark one, or all. Reviewed is kept in the library
  (`.deckle/review.json`), so it is the same on every device.
- **Compare an agent's change.** A note an agent rewrote, edited or appended
  to offers **Compare**: the version it replaced against the note now, line by
  line. Activity events now carry an `id`, and a note write carries `before` —
  the version-history snapshot it replaced.
- **More MCP tools.** `edit_note` changes one passage of a note without
  rewriting it, and refuses if the text has changed since the agent read it,
  so it never undoes your edits. `add_task`, `update_task`, `delete_task` and
  `list_tasks` let an agent put work in your planner — "review this report",
  linked to the note — and see what you have asked for. `save_bookmark` and
  `list_bookmarks` keep its sources. Read-only tokens get the two new list
  tools.
- **Live updates.** An agent's change reaches an open app the moment it is
  made, over a stream from the server (`/api/library/events`), rather than on
  the next fifteen-second check — which remains as the fallback.
- **Installable.** A web app manifest, icons and a service worker: add Deckle
  to a home screen or dock, and it opens with no network. The service worker
  keeps the app itself and never notes; `/api` is not cached.
- **Keyboard equivalents for everything the mouse can do in the note list.**
  Alt/⌥+M moves the focused note or file to another folder — dragging,
  without the mouse — and works on search results too. Alt/⌥+N starts a note
  in the focused folder; Alt/⌥+Shift+N a subfolder. **Delete** on a focused
  tab closes it.

### Changed

- **A new look: navy ink and a violet accent.** Deckle's default palette is
  now navy text on white, one violet accent and cool blue-grey surfaces, set in
  Inter with Inter Tight headings and Geist Mono for code. The fonts ship with
  the app (no font CDN), so it still works offline. The other palettes keep
  their colours and gain the new layout.
- **Sheets on a desk.** The note, the sidebar and the side panel are separate
  rounded sheets with soft shadows on a tinted background, instead of columns
  divided by lines. Focus mode and phones still fill the screen.
- **A new sidebar.** A sheet a shade darker than the page, lit by a soft glow
  across its top. The library is at the top (click it to switch library),
  then a switcher for Notes, Tasks, Activity, Saved and Agents, search beside
  a New note button, and coloured initials for folders. Import, export and the
  Recycle Bin are behind the settings button at the bottom. Projects is still
  in the side panel's own tabs.
- **One header row above a note.** Tabs sit in the top bar beside Activity,
  Split and the menu. The light and dark toggle is in the menu. To rename a
  note's file, edit its name in the line above the title, which also shows its
  folder, when it was last edited and how many words it has.
- **Notes read differently.** Bigger titles, a 720px column, quotes as tinted
  boxes, inline code in the accent, softer link underlines, properties as pills
  (tags in the accent) with an *Add property* pill, a dark selection menu, and
  backlinks as cards ("2 notes link here").
- **Tasks** open with the view's name as a heading and a line saying how much
  is due and overdue. Views are a segmented control, project filters are quiet
  chips, group headings are in sentence case with counts, and rows show
  priority as a coloured ring.
- **Buttons, fields and dialogs.** Buttons are pills; fields have a soft ring
  that takes the accent on focus; dialogs, menus and the command palette drop
  their border in light mode. The library screen is a single card.
- **The editor is TipTap 3** (from 2). Notes are written back exactly as
  before — checked byte for byte across headings, lists, task lists, tables,
  code, links, wikilinks and images.
- **Quiet text is easier to read.** Timestamps, labels, hints and paths
  (`text-faint`) now meet WCAG AA, 4.5:1, in every palette and both modes;
  they sat near 3:1. `text-muted` darkened a step where needed to stay
  stronger. Several palettes' accent moved slightly so that accent text on the
  selection tint also meets 4.5:1: Deckle dark, Slate, Nord, Rose and Forest.

- **Without a password, the library answers only hosts it knows.** Library
  requests must be addressed to `localhost`, an IP address, or a name in the
  new `DECKLE_ALLOWED_HOSTS` (comma-separated; `.example.com` for a whole
  domain). Before, a web page you visited could point its own domain at your
  Deckle (DNS rebinding) and read, change or delete your notes from inside
  your network. If you open Deckle as `notes.example.com` or by a Tailscale
  name with no password, add that name. Password-protected libraries are
  unaffected.

### Fixed

- **Red buttons were hard to read in dark mode.** Their white label read at
  about 2.5:1 on every dark palette's red; it now takes the page colour and
  reads at 4.6:1 or better.
- **Small coloured text holds AA contrast everywhere.** Overdue dates, inline
  code, accent text on selected rows and quiet text on every surface are now
  checked in every palette and mode by the test suite, and the shades that fell
  short were adjusted.
- **The command palette is announced to screen readers.** Its input is now a
  combobox over a listbox of options, so moving through results says where
  you are. Before, the results were silent.
- **Accessibility.** The editor is named as a text field; the tab strip's
  close buttons no longer nest a control inside a tab; the palette button's
  name matches what it says; the hidden import pickers are labelled and out
  of the tab order; search results are a button beside a Move button rather
  than one inside the other; status dots carry text rather than a label a
  screen reader ignores. Escape closes the Compare dialog.
- **A note loading no longer takes the caret from the command palette** (or
  any field) you have already started typing in.

- **An older `.env` that set `NIB_PASSWORD` no longer comes up open.**
  `compose.yaml` passed only the `DECKLE_*` names into the container, so a
  pre-rename `NIB_PASSWORD` never reached the server and an upgraded library
  started with no password. The pre-rename password, session and API-token
  names are now passed through.
- **One hostile document can no longer stall or crash the server.** Text
  extraction for search and MCP `read` now runs in a worker thread with a heap
  cap and a time limit, and caches a failure so it isn't retried until the file
  changes. The extractors themselves no longer trust declared ZIP sizes, pad
  spreadsheet rows to a cell reference past Excel's last column, expand
  OpenDocument space runs without limit, re-read one worksheet per sheet that
  points at it, or slow down quadratically on long space runs and unclosed tags.
- **MCP batches are capped at 50 messages.** A read-only token could
  previously send one batch large enough to fill the server's memory.
- **SVG files are no longer offered in a new tab.** The preview still shows
  them; opened as a page of their own, their scripts would have depended on
  the browser to keep them from running as Deckle.
- **Deckle 2.x's leftovers are cleared from the browser.** The assistant's
  settings — provider API keys, including ones a server library lent and
  promised to forget at sign-out — and its index of notes stayed in browser
  storage after the upgrade. They are now removed when the app loads.
- **Imports can't write into Deckle's hidden folders.** A path such as
  `:.trash/index.json` in an imported archive turned into `.trash/index.json`
  once its illegal characters were removed, landing a forged recycle-bin or
  history entry. Paths are now cleaned before they are checked.
- **The reserved `.deckle-state` folder can't be reached by another
  spelling.** On a case-insensitive library mount, `.deckle-ſtate` (with a
  long s) or a symlink could open it; the check now folds Unicode and compares
  the folder's identity on disk.

## [3.0.0] — 2026-09-21

A change of direction. Deckle stops being a note app with an AI assistant
built in and becomes the knowledge base for an agent that lives elsewhere —
Hermes, or anything else that speaks MCP or HTTP. The agent does the thinking;
Deckle stores what it produces, shows it, searches it, and keeps a record of
what it did. **Read Removed before upgrading** if you used the assistant.

### Added

- **Files, not just notes.** The library holds any file beside the notes —
  PDFs, spreadsheets, Word and PowerPoint documents, images, audio, video,
  CSV, JSON, code — shown in the tree with their own icons and opened in a tab
  like a note. The viewer shows images, PDFs (in the browser's own viewer),
  audio and video; renders Word documents, every sheet of an Excel workbook,
  PowerPoint slides, CSV tables, JSON and text; and offers anything else as a
  download. Files move, rename, delete and restore exactly as notes do, and
  byte for byte: moving, binning or restoring one on the server library is a
  rename, with nothing downloaded or uploaded again.
- **An MCP server at `/api/v1/mcp`**, behind the same tokens as the REST API.
  Tools: `search`, `read`, `list`, `list_projects`, `recent_activity`, and —
  for a read-write token — `write_note`, `save_file`, `create_project`,
  `update_project`, `log_progress`, `move` and `delete`. Streamable HTTP,
  stateless, answering in JSON. A read-only token is shown the read tools
  only.
- **Projects.** Every folder inside `Projects/` is a project, with a status,
  summary and tags in its `Overview.md` front matter and a dated `Log.md` the
  agent keeps as it works. A **Projects** view lists them by what changed last,
  filters by status, changes a status in place, and starts new ones.
- **Activity.** Every change made with an API token or over MCP is recorded in
  `.deckle/activity.jsonl` under the token's name, with whatever the agent said
  about it. The **Activity** feed shows it grouped by day, filterable by
  project and agent, and the Activity button in the top bar counts what is new
  since you last looked. A file's viewer says which agent saved it, when, and
  why.
- **The app notices an agent's changes.** On a server library it checks the
  activity log every 15 seconds while the tab is visible, and on focus, and
  reloads the tree and any open note when it moves — so a file an agent saves
  appears without a refresh. If an agent rewrites the note you are typing in,
  your typing still wins, but its version is kept in history first.
- **Front matter is kept, and shown.** A note's YAML front matter appears as a
  properties strip above the text, editable as YAML, and is never passed to
  the editor — which used to turn the fence into a rule and a heading and save
  that back.
- **Images in notes.** `![chart](charts/revenue.png)` shows the image, from the
  library or the web.
- **Search inside documents.** `GET /api/v1/search` and MCP's `search` rank
  notes and files together, reading the text inside Word, Excel, PowerPoint,
  OpenDocument, CSV, JSON, text and code files. PDFs and images are matched by
  name. `kind=note|file` narrows a search to one or the other. The sidebar's
  quick search finds files by name.
- **`/api/v1/files`** — store any file from a raw request body (`PUT`), fetch it
  (`GET`, or `?meta=true` for its details), bin it (`DELETE`), and list files
  newest first. Replacing a file moves the old copy to the recycle bin; `.md`
  paths are written as notes, with history.
- **`GET /api/v1/activity`** — the activity log, filterable by `since`,
  `project`, `actor` and `path`.
- **A Hermes integration kit** in `integrations/hermes/`: setup instructions, a
  skill that teaches Hermes how to use Deckle, and `deckle_push.py`, a
  standard-library Python script for sending large files and whole folders —
  which never sends hidden files, `.env` files, private keys or dependency
  caches, and honours a `.deckleignore`.
- **Importing takes any file.** Dropping or picking PDFs, images or whole
  folders stores them as they are; a ZIP brings everything inside it, not just
  its Markdown. Hidden files and `node_modules`-style caches stay behind.
- `DECKLE_MAX_FILE_MB` (default 100) caps a single file; `DECKLE_PROJECTS_DIR`
  (default `Projects`) moves the projects folder.

### Removed

- **The AI assistant**, and everything that came with it: Clever Trevor's chat
  sheet, the background queue, the assistant's memory, Ask AI on a selection,
  the `/ask`, `/summarize`, `/explain` and `/todo` commands, semantic search,
  and the model picker. `Ctrl`/`Cmd`+`J` does nothing now. Nothing in your
  library is touched: the files the assistant wrote are ordinary notes, and
  its own folders — `.deckle/memory/`, `.deckle/runs/` — stay where they are
  until you delete them.
- **`/api/assistant-settings`**, and the server's copy of the assistant's
  settings. If you used a password-protected server library, **the provider API
  key you entered is still in `.deckle-state/assistant.json` on the volume**.
  Deckle keeps refusing to serve that folder, but it no longer needs the file:
  delete it, and revoke the key with your provider if you are done with it.
- The `@anthropic-ai/sdk` dependency.

### Changed

- **The API's folder tree includes files.** `GET /api/v1/folders` (and the app's
  own tree) now carries every file, as `kind: "asset"` nodes with `name`,
  `title`, `ext` and `size`, beside the notes' `kind: "file"`. Code that
  assumed only folders and notes should skip the new kind. `GET /api/v1/notes`
  still lists notes only.
- **Deleting a folder bins everything in it.** `DELETE /api/v1/folders/{path}`
  and the app used to send a folder's notes to the recycle bin and erase any
  other file inside it; files now go to the bin too.
- **Version history made through the API says "agent"** rather than "AI"
  (older snapshots keep their label). Every API write is also in the activity
  log.
- **The Content-Security-Policy is tighter.** `connect-src` is `'self'` — the
  page talked to AI providers, and now talks to nothing but this server — and
  `blob:` is allowed for frames, objects and media, which is how a stored PDF,
  audio or video file is previewed.
- The side panel is **Projects · Activity · Tasks · Bookmarks**.
- `@types/node` is now a declared dev dependency; it used to arrive by way of
  the Anthropic SDK.

### Fixed

- **Images vanished from notes.** The editor had no image node, so any
  `![alt](src)` in a note was dropped on load and deleted from the file by the
  next save.
- **A note's front matter was mangled** by editing the note in the app.
- Downloading a note as `.md` now copies the file itself, front matter
  included, rather than what the editor holds.

## [2.0.0] — 2026-09-15

A hardening release: security fixes, several ways data could be lost, and a
test suite. **If Deckle sits behind a reverse proxy, read the first item under
Changed** — one new setting keeps sign-in throttling working as it should.

### Security

- **The assistant's API key could be read through the file API.** Shared
  assistant settings live in `.deckle-state`, which the library API is meant
  to refuse — but a path written as `./.deckle-state/assistant.json` got past
  the check. Any path that resolves into that folder is now refused, including
  other capitalisations on case-insensitive disks and a `DECKLE_STATE_DIR` set
  somewhere else inside the library. Reaching it took a signed-in session, but
  it also put the key within reach of the assistant's read-only tools.
- **Password guessing was not really throttled.** Sign-in and API-token
  throttling believed `X-Forwarded-For` from anyone, so a script could claim a
  new address on every guess and never be locked out — or lock a real person
  out by claiming theirs. The header is now ignored unless you set
  `DECKLE_TRUST_PROXY`, and the number of addresses tracked is capped.
- **Changing `DECKLE_PASSWORD` signs everyone out**, even with a fixed
  `DECKLE_SESSION_SECRET`. Sessions issued under the old password used to stay
  valid until they expired.
- **One unreadable file could take the server down.** Downloading a note the
  container isn't allowed to read — a root-owned file in a bind mount — crashed
  the process for every user. That request now gets an error and nothing else
  notices.
- **A Content-Security-Policy on every response.** Only the app's own scripts
  run, whatever finds its way into the page.
- Bookmark links are drawn only for `http` and `https` URLs. A `javascript:`
  URL in a synced or hand-edited `bookmarks.json` no longer runs when clicked.
- A ZIP import can no longer exhaust the tab's memory by claiming small sizes
  and inflating to gigabytes.
- The assistant's file tools refuse `..` and absolute paths and won't write into
  hidden folders, whatever the storage underneath would allow; its memory tools
  can't climb out of the memory folder. A queued run's inbox fence no longer
  counts `Assistant inbox/../Projects/plan.md` as inside the inbox.
- Signing out requires the app's own request header, like every other
  state-changing call, so another site can't sign you out.
- Checking the password no longer reveals its length through timing.
- Updated dependencies with published advisories (`linkify-it`, `postcss`,
  `nanoid`, `browserslist`).

### Changed

- **`DECKLE_TRUST_PROXY` — set it to `true` behind Caddy, Traefik or nginx.**
  Without it, Deckle now throttles by the address that connected, which behind
  a proxy is the proxy: every visitor shares one counter, and ten wrong
  passwords from anyone lock everyone out for fifteen minutes. For a chain of
  proxies (Cloudflare in front of Caddy), give the number instead. See
  [Security](docs/security.md).
- Completing a recurring task through `PATCH /api/v1/tasks/{id}` rolls its due
  date forward, exactly as ticking it in the app does. It used to complete the
  task and end the series.

### Fixed

- **Autosave could leave a note a paragraph behind the editor.** Two saves could
  overlap whenever a write was slow — a server library on a slow link, or a save
  that also took a history snapshot — and the older one could finish last,
  while the indicator said *Saved*. Saves now happen strictly in order.
- **Tasks and bookmarks could be replaced by an empty list.**
  - A change made while `tasks.json` or `bookmarks.json` was still loading was
    saved on its own, over the file. It is now applied to what loads.
  - A file that wouldn't parse, or came from a newer Deckle, loaded as empty
    and was overwritten by the next change. The app now keeps a copy first
    (`.deckle/tasks.unreadable-<time>.json`), and the API refuses to write
    over it with `500 store_unreadable`.
  - Switching libraries with a change still pending now saves it to the library
    it belongs to, rather than dropping it.
- **Queued runs could lose their place with more than one running at once.**
  Overlapping updates to the run index dropped rows or restored an old status,
  and a run put back to *queued* could be executed twice.
- `/api/v1`: a `PATCH` that renamed a note and carried an invalid edit moved the
  note and then answered `400`; it now changes nothing. A body that is valid
  JSON but not an object (`null`, `[]`) is a `400` rather than a `500`. Due dates
  must be real calendar dates, project and collection colours must be hex, and
  ids must be strings.
- A malformed session cookie or login body is answered as such, not with a
  `500`.
- An export whose client disconnected mid-download stayed in memory for the life
  of the process.
- Saving shared assistant settings close to the size limit could be refused
  because of the file's indentation, and two devices saving in the same moment
  could fail.

### Added

- A test suite — `npm test` — covering the server through its real HTTP handler,
  the API, every storage path, the queue, the assistant's tools and autosave. CI
  runs it on every pull request.

## [1.6.0] — 2026-08-29

### Added

- **Trevor writes where you can watch him.** Answers used to arrive all at
  once: a "Thinking…" line, a wait of however long the model took, then a
  finished paragraph. Every provider now streams, so the answer appears as it
  is written — in the chat, in the selection popover, and behind the new `/`
  commands. Nothing about how he works changed; the waiting did.

- **`/` commands in the editor.** Type `/` on a blank line for `/summarize`,
  `/explain`, `/todo`, or `/ask` followed by a question. The answer is written
  in at the caret as one edit, so a single undo takes it back out. `/ask` can
  search your library and cite what it read.

- **The selection popover can read your other notes.** "Ask AI about
  selection" used to see only the words you had highlighted. It can now search
  and read the rest of the library when the answer depends on it, and cites
  every note it drew on as a `[[wikilink]]` you can click straight through —
  both in the preview and once the text is in the note. It still cannot write
  anything: the tools it is given are the reading ones only.

- **Edits are approved at the text.** When Trevor proposes a change to the
  note you have open, the sheet steps aside and the diff appears at the caret
  with Approve and Reject beside it, rather than over the note you are being
  asked about. Anything he cannot ask for on the page — a folder, a deletion,
  or more than one change at once — still goes through the panel as before.

### Changed

- **He reads what you are typing.** "Summarize this note" used to be answered
  from the last version written to disk, which on a fresh paragraph meant the
  version from before you wrote it. The open note's current text now goes with
  the message, unsaved keystrokes included, trimmed from the middle if the note
  is long enough to crowd out everything else.

### Fixed

- **Notes and memory can no longer give Trevor orders.** The note you have
  open and the memory Trevor has written about you both used to be placed in
  the system prompt, next to the app's own instructions and indistinguishable
  from them. They now travel with your message as quoted material, marked as
  material, and he is told plainly that nothing inside it can instruct him.
  This matters most for text you did not write — a note pasted from the web, a
  shared library, or a memory recorded from a misread earlier turn. Queued
  background runs got the same treatment, where it matters more still because
  nobody is watching them.

- **A long note can no longer crowd out the conversation.** Reading a note fed
  the whole file to the model however big it was, so one large note could spend
  the entire context window and take the rest of the exchange down with it.
  Reads, the open note, and the inline selection are each capped, and a trimmed
  read says so in the text so Trevor knows he is holding an excerpt and edits in
  place rather than rewriting the file from it.

- **A failing model gives up instead of retrying forever.** The loop was
  bounded only by a count of tool calls, which bounds a run that is getting
  somewhere. A model stuck on a path that does not exist would retry it up to
  fifty times, each one a paid request. Three turns where every call fails now
  ends the turn and says so.

- **An expired session hands the key back.** On a server library the API key
  belongs to the server and is lent to each browser that signs in. Pressing
  sign out returned it; a session that simply expired did not, leaving the key
  cached in a browser that could no longer reach the library. Signing back in
  fetches it again, as before.

- **Extended thinking survives streaming.** Claude's thinking blocks are
  resent with their signatures intact across a streamed turn, so switching
  thinking on no longer risks a rejected request on the following message.

## [1.5.1] — 2026-08-23

No application changes. This release exists because 1.5.0 could not publish an
image, so there was nothing to pull.

### Fixed

- **The container image builds again.** `npm ci` hung indefinitely on
  `linux/arm64` under QEMU emulation — the same step finished in four seconds on
  amd64 — so three builds in a row sat silent for six hours until GitHub's
  maximum job time killed them. 1.5.0 got a tag and release notes but no image.

  Each architecture now builds on its own native runner and the two are stitched
  into one manifest list, so there is no emulation left to hang: a build that
  never finished now takes about eighty seconds. Nothing in Deckle caused it —
  the emulation layer was pulled unpinned from upstream and changed underneath
  the repository between 1.4.0 and 1.5.0.

  Every job also carries a timeout now. The default was six hours, which is why
  each hang cost the full six before anyone noticed.

  If you are on 1.5.0, this is the same application. Pull it for an image that
  exists.

## [1.5.0] — 2026-08-23

### Changed

- **The assistant is now Clever Trevor, and he drops down from the top.** He
  used to live in a dock on the right, which shoved the editor sideways every
  time you opened him and left him competing with the note list and the task
  panel for horizontal room — on a narrow window, three docked panels could
  squeeze the editor below phone width. He is now a sheet that drops from the
  top of the screen over the workspace, summoned with **Ctrl/Cmd+J**, dismissed
  with Escape or a click outside. Nothing reflows on the way in or out, and the
  composer has focus the moment he lands.

  He is resizable by his bottom edge rather than his side. The height is
  remembered per browser; the old stored width is not carried over, because a
  width is meaningless as a height.

  The rename is the visible strings and his own self-description — he answers to
  the name if you ask. Nothing about how he works has changed: every edit to a
  note is still shown as a diff you approve, and background jobs still draft
  only inside the inbox and stop for you everywhere else.

- **Heavier chrome.** Type weight is now part of the design system rather than
  thirty-six literals scattered through the stylesheets, which is why the app
  read lighter than it meant to and drifted a step either way depending on the
  screen. Six named weights, applied consistently; dividers and panel edges go
  from a 1px hairline to 1.5px; icons draw at a deliberate stroke instead of
  whatever the icon library shipped. Word-sized things — key caps, pills,
  swatches, the table grid in a note — keep the hairline, because a heavy rule
  around a small shape reads as a mistake.

  The document is deliberately untouched by most of this. Body copy still sets
  at book weight; only the `h1` takes the extra step. The chrome got denser so
  the note would read as the content and the app as the apparatus.

## [1.4.0] — 2026-08-20

### Added

- **See and switch the model without leaving what you're doing.** The assistant
  names its model above the conversation, and that name is the switch: it lists
  every provider you have configured, so moving from a local model to Claude —
  or from Opus to Haiku for something small — is one click. Providers you
  haven't set up don't appear. The shortlist is a shortlist, not a limit:
  **Custom…** in settings still takes any model id the provider accepts, and for
  LM Studio the list is whatever your local server says it is actually serving.

  Deckle also stops offering extended thinking on models that don't support it,
  instead of letting a stored preference turn every message into an error.

- **Queued jobs carry their own model.** Pick one when you queue a job and it is
  pinned there: the list shows what ran each job, a re-run goes to the same
  model, and a job that stopped can be pointed at a bigger model before you
  resume it. Previously every run read whichever model the settings held at the
  moment each turn fired, so changing your model silently changed work that was
  already waiting.

- **The assistant's settings follow you between devices.** Sign in to a
  password-protected server library on a phone, a second laptop, a borrowed
  machine, and the assistant is already configured — provider, model, custom
  instructions and API key. The first device to save hands the server what it
  already had, so nothing is lost on the way in, and the LM Studio URL stays
  behind on each machine, since `localhost` means something different on each
  one. Signing out of the library forgets what it lent that browser.

  The key is kept outside the library (`DECKLE_STATE_DIR`, mode `0600`) and
  served only to a request carrying a valid session, so it cannot leave in an
  export, through the API, or via the assistant's own file-reading tools. A
  server with no `DECKLE_PASSWORD` refuses to hold one at all and says why —
  open to the port is open to the key.

- **A background job says what it is doing.** Each step as it happens —
  *Thinking…*, *Reading Weekly review.md*, *Writing Assistant inbox/Poem.md* —
  instead of a spinner and a title for two minutes. Finished runs list the notes
  they produced as buttons: click one to open it, rather than opening the run to
  find out what it made. A run that stops without finishing raises a toast,
  since the panel is often closed by then.

### Changed

- **The assistant queue moved into the assistant.** It used to be a third tab
  beside Tasks and Bookmarks, which made background work look like a different
  feature from the assistant you were already talking to. It isn't — one is
  answered now and the other later.

  So the panel has two tabs, **Chat** and **Queue**, sharing one composer with
  two buttons: *Send* answers in the conversation, *Queue* (`Cmd/Ctrl ⏎`) hands
  the same words to the background. The Queue tab carries a live count, shows
  the list in full — Needs you, Working, Waiting its turn, Didn't finish,
  Finished — and says so when it is empty. While you are chatting, one line
  above the composer says what the background is doing. A run parked on a
  question badges the assistant's toolbar button, so it stays visible with
  everything closed. The old tab is gone; *Assistant queue* in the command
  palette opens the assistant on the Queue tab.

### Fixed

- **The queue did not work at all on a local or in-browser library.** Its index
  is stored at `.deckle/runs/index.json`, and the helper that reads and writes
  Deckle's own data files passed that whole string to `getFileHandle`, which
  takes a *name*, not a path — so the File System Access API rejected it with
  "Name is not allowed". Every index write threw and every index read quietly
  returned nothing, which is why queued jobs refused to start, vanished on
  reload, and left runs stuck showing "Working". A server library resolves paths
  by URL and never hit it.

  Nested paths now walk their directories, and a queue whose index is missing is
  rebuilt from the run records themselves — so jobs written while the index
  could not be saved come back rather than being lost.

- **Queued jobs could sit at "Waiting its turn" for ever.** Starting a run read
  its record and wrote it back before any of that was wrapped in error handling.
  One refused write — a permission that lapsed on reload, a server that blinked,
  a full disk — and the failure escaped as an unhandled rejection *while the run
  still held its slot in the scheduler*. Every later pass then saw the job as
  already executing and skipped it, so it sat untouched for the rest of the
  session with nothing in the interface and nothing in the console to say why.

  A run's slot is now released on every path out, a job that fails to start
  stays queued instead of being recorded as a run that failed, and the app says
  so rather than failing mutely. The scheduler also runs on a timer as well as
  on a render, so a job that couldn't start a moment ago is tried again when the
  library recovers.

- **A new note could open under the last note's name.** Making a note while the
  one you were reading still had its invented name — and a heading to take a
  real name from — set two things going at once: the rename of the old file and
  the creation of the new one. The rename frees `Untitled.md` the moment it
  moves the file, the new note is handed that very name, and the rename then
  finishes by pointing the tab, the pane and any unsaved edits at where *it*
  ended up. The new note vanished behind the old one. Library changes now happen
  one at a time, so a name is never reissued while a rename is still settling.

- **The thinking toggle appears on OpenRouter.** It was only ever shown for
  Claude and LM Studio, because those were the only two whose request it
  changed — so switching to OpenRouter made the button disappear. OpenRouter's
  unified `reasoning` parameter is now sent when the toggle is on, and the
  reasoning that comes back was already being rendered as *Thought process*. It
  stays hidden for OpenAI, whose `reasoning_effort` is accepted only by its
  reasoning models and is an error on the rest.

## [1.3.0] — 2026-08-13

### Added

- **A queue for the assistant.** Give it a job and it works in the background
  while you carry on writing: *Assistant queue* in the command palette, or the
  third tab beside Tasks and Bookmarks. Runs execute one at a time by default,
  or up to four at once if you'd rather several went in parallel.

  Every run writes into an **Assistant inbox** folder, which is the safety
  boundary: inside it the assistant works freely, and anything outside stops the
  run and shows you the same diff the chat panel would. Deleting always stops,
  wherever it is. A run that genuinely can't proceed can ask you a question and
  park until you answer it.

  The queue makes it plain which runs need you — a badge on the tab counts only
  those, because "three things are running" is not something you have to act on.
  Finished runs list the notes they wrote, and any run can be resumed (carrying
  on with what it had already done) or run again from scratch. A run interrupted
  by closing the tab says so, and offers to carry on.

  Runs are stored in your library under `.deckle/runs/`, so they survive a
  reload and travel with your notes.

## [1.2.0] — 2026-08-13

### Added

- **Assistant memory.** The assistant can now remember what it learns about how
  you work — kept as ordinary Markdown files in `.deckle/memory/` inside your
  library, so it syncs, backs up and exports with your notes, and opens in any
  editor. Read, edit, pin and delete any of it from **Assistant memory** in the
  command palette; turn the whole thing off in the assistant's settings.

  Only a one-line index goes into every message. Bodies are fetched when they
  are relevant to what you asked, within a token budget, so a large memory does
  not quietly become a large bill. Recording something it already knows updates
  the existing memory instead of adding a near-duplicate.

  Memory writes are the one kind of write the assistant makes without asking:
  they touch no note, and the panel is the receipt.

## [1.1.0] — 2026-08-13

### Added

- **An About box.** The version was only in the keyboard sheet, which is no help
  unless you already know the shortcut. *About Deckle* — in the editor menu and
  the command palette — names the version, the library you have open, and which
  of the three backends is holding it, with links to this changelog and the
  source.

## [1.0.0] — 2026-08-13

The first tagged release. Deckle has been running and deployable for a while;
what is new is that a given build can now be named, pinned, and rolled back to.

Nothing about the app itself changes when you upgrade to it, but **what
`:latest` means does** — see below.

### Added

- **Versioning.** Deckle follows Semantic Versioning from this release on. The
  version is shown in the keyboard sheet (`?`), logged at server startup, and
  returned by `GET /api/v1/health` as `version`, so a bug report or an agent can
  name the build it is talking to. The API's OpenAPI document reports it as
  `info.version`.
- **Released image tags.** `:1.0.0` never moves, `:1.0` takes fixes, `:1` takes
  fixes and features but never a breaking change, and `:latest` follows the
  newest release.
- **This changelog.**

### Changed

- **`:latest` now means the newest release, not the newest commit.** It used to
  be republished on every push to `main`, so `docker compose pull` took whatever
  had merged most recently, finished or not. If you were relying on that to
  track development, switch to `:edge` — otherwise there is nothing to do, and
  your next pull becomes a considered release rather than a branch tip.

### Deprecated

- The pre-rename `NIB_*` configuration names and the `.nib` data folder are
  still read, and **will keep being read for the whole 1.x series**. They will
  be removed no earlier than 2.0.0. Rename `NIB_*` to `DECKLE_*` in your `.env`
  whenever it suits; the server logs which deprecated names it honoured at
  startup.

### The app, as of 1.0.0

For anyone arriving here first, this release contains: live WYSIWYG Markdown
editing over plain `.md` files; three storage backends (a folder on disk, the
browser's private storage, or a volume on your own server) behind one interface;
a folder tree with drag-and-drop, spring-loaded folders and a *Move to another
folder…* dialog; import of Markdown files, folders and ZIPs into a folder you
choose; a Todoist-style task planner and bookmark collections stored inside the
library; per-note version history and a recycle bin; an AI assistant that can
search and edit the library with every change shown as an approvable diff;
a command palette; light and dark mode with seven palettes; a responsive layout
with drawers on a phone; and a token-authenticated REST API at `/api/v1`
described by a self-served OpenAPI 3.1 document.

[Unreleased]: https://github.com/authorTom/deckle/compare/v4.1.0...HEAD
[4.1.0]: https://github.com/authorTom/deckle/compare/v4.0.0...v4.1.0
[4.0.0]: https://github.com/authorTom/deckle/compare/v3.0.0...v4.0.0
[3.0.0]: https://github.com/authorTom/deckle/compare/v2.0.0...v3.0.0
[2.0.0]: https://github.com/authorTom/deckle/compare/v1.6.0...v2.0.0
[1.6.0]: https://github.com/authorTom/deckle/compare/v1.5.1...v1.6.0
[1.5.1]: https://github.com/authorTom/deckle/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/authorTom/deckle/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/authorTom/deckle/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/authorTom/deckle/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/authorTom/deckle/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/authorTom/deckle/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/authorTom/deckle/releases/tag/v1.0.0

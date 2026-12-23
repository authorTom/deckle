# Features

[← Back to the README](../README.md)

## Working with agents

### Briefs

A brief hands a piece of work to an agent. Write one in the **Agents** tab:

- the project and the instructions
- files to work from (folders and ZIPs included)
- what you want back: Word, PowerPoint, Excel, PDF and so on
- optionally the agent, a priority, dates and a repeat

An agent checking on a schedule takes the next brief, reports progress live on
its card, and asks you a question if it gets stuck. When it delivers, you
**Approve** or **Request changes**. Each run of a repeating brief is filed in its
own dated folder.

Deckle never runs anything itself: the agent asks for work. A brief is a folder
of plain files (`Brief.md`, `Context/`, `Output/`, `Run.md`).

### Projects

Every folder in `Projects/` is a project. `Overview.md` holds its status, summary
and tags, and the agent keeps a dated `Log.md`. Open the Projects view from the
side panel or the command palette.

### Activity and review

- Every change made through the API or MCP is recorded under the name of the
  token that made it, with the agent's reason.
- New work waits under **To review** until you mark it reviewed. That is stored
  in the library, so it holds on every device.
- **Compare** shows a note before and after an agent's change, line by line.
- Changes appear in an open app immediately. Behind a proxy that blocks
  streaming, they appear within about 15 seconds.

### Search

API and MCP search rank notes and files together. They read the text inside Word,
Excel, PowerPoint, OpenDocument, CSV, JSON, text and code files. PDFs and images
are found by name, and by the notes that link to them.

### MCP tools

A read-only token is offered only the reading tools.

| For | Tools |
| --- | --- |
| Reading | `search` `read` `list` `list_projects` `get_project_context` `recent_activity` `list_briefs` `list_tasks` `list_bookmarks` |
| Notes and files | `write_note` `edit_note` `save_file` `move` `delete` |
| Projects | `create_project` `update_project` `log_progress` |
| Briefs | `next_brief` `report_progress` `ask_user` `deliver_file` `complete_brief` `create_brief` |
| Tasks and bookmarks | `add_task` `update_task` `delete_task` `save_bookmark` |

For large files and whole folders, agents can use the
[push script](../integrations/hermes/README.md#sending-files-and-folders). It
never sends hidden files, private keys or dependency caches.

## Writing

- **Live Markdown.** Type `# `, `**bold**` or `- list` and it renders as you go.
- **`/` menu.** Insert headings, lists, tables, code, images, note links or the date.
- **Paste or drop files.** They are saved in an `Attachments` folder beside the
  note. Nothing is overwritten.
- **Today's note.** `Ctrl`/`Cmd`+`Shift`+`D` opens `Journal/YYYY-MM-DD.md`.
- **Wikilinks and backlinks.** `[[Note]]` and `[[report.pdf]]` both work, and
  every note and file shows what links to it.
- **Properties.** YAML front matter shows as pills above the note.
- **Version history.** Snapshots are saved as you type, and before an agent
  rewrites a note. Deckle keeps 20 per note.
- **Split editor, tabs and focus mode.**

## Organising

- **Any file type.** PDFs, Office documents, images, audio, video, CSV, JSON and
  code open in a tab. Anything else is a download.
- **Folders.** Drag notes and files between them, or use *Move to another
  folder…*, which can also create the folder.
- **Command palette.** `Ctrl`/`Cmd`+`K` runs any command and finds any note or file.
- **Tasks.** Inbox, Today and Upcoming, with projects, priorities and repeats.
  Select text in a note and press `Ctrl`/`Cmd`+`Shift`+`A` to make it a task.
- **Bookmarks.** Save links into coloured collections, with comments.
- **Recycle bin.** Deleted notes and files can be restored, and so can files an
  agent replaced. Deleted tasks have their own bin, cleared after 30 days.
- **Import and export.** Import files, folders or ZIPs. Export one note as
  Markdown or PDF, or the whole library as a ZIP.

## Anywhere

- Works on desktop, tablet and phone, in light or dark mode, with several palettes.
- Installs to your home screen or dock. The app itself opens offline; notes are
  never cached by it.
- The [iPhone and iPad app](ios.md) keeps the whole library on the device and
  syncs with your server when it can.

## Where notes are stored

| Library | Browsers | Where your files live | Agents can use it |
| --- | --- | --- | --- |
| A folder on your computer | Chrome, Edge, Brave, Opera (desktop) | A real folder you choose | No |
| Private browser storage | Any, including Safari and Firefox | Inside the browser, not in a folder you can open | No |
| Your own server | Any, including phones | A Docker volume, or a folder you mount | Yes |

All three use the same layout, so you can copy a library between a folder and a
server. Deckle never copies notes between them for you. Switch library from its
name at the top of the sidebar, or from the command palette.

Deckle keeps its own data in hidden folders inside the library: `.deckle` (tasks,
bookmarks, activity), `.history` (versions) and `.trash` (recycle bin).

## Keyboard shortcuts

Press `?` in the app for the full list.

| Shortcut | Action |
| --- | --- |
| `Ctrl`/`Cmd` + `K` | Open the command palette |
| `Ctrl`/`Cmd` + `Alt` + `N` | New note |
| `Ctrl`/`Cmd` + `Shift` + `D` | Open today's note in `Journal/`, making it if need be |
| `/` | In a note: insert a heading, list, table, image, the date… |
| `Ctrl`/`Cmd` + `Shift` + `A` | Capture selection as a task / toggle the task panel |
| `Ctrl`/`Cmd` + `Shift` + `F` | Toggle focus mode |
| `Ctrl`/`Cmd` + `Shift` + `W` | Close the current tab |
| `Alt`/`⌥` + `M` | In the note list: move the note or file to another folder |
| `Alt`/`⌥` + `N` | In the note list: new note in that folder (`Shift` too for a subfolder) |
| `Delete` | In the note list: move to the Recycle Bin. On a tab: close it |
| `?` | Every shortcut |
| `Esc` | Close the topmost dialog / exit focus mode |

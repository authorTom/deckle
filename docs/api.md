# API and MCP

[← Back to the README](../README.md)

## Connecting an agent

An agent reaches Deckle two ways, with the same tokens:

- **MCP**, at `/api/v1/mcp` — the way to connect an agent framework such as
  Hermes, Claude Code or anything else that speaks the Model Context Protocol.
  Streamable HTTP, stateless, bearer-token authenticated. Its tools are listed
  under [MCP tools](features.md#mcp-tools).
- **REST**, at `/api/v1` — for scripts, and for agents that generate tools from
  an OpenAPI document. See below.

[**Connecting Hermes**](../integrations/hermes/README.md) walks through the whole
setup: a token, the `mcp_servers` entry in Hermes's `config.yaml`, the Deckle
skill that teaches Hermes how to organise its work, and the push script for
large files and folders. For any other MCP client the entry is the same shape:
the URL `https://your-deckle/api/v1/mcp` and a header
`Authorization: Bearer <token>`.

## REST API

Deckle can expose the whole knowledge base over HTTP at `/api/v1`, so an agent can
search your notes and documents, answer from them, write new notes, store files
of any type, and file tasks and bookmarks — everything the app can do, without
a browser. Every write is recorded in the activity log under the name of the
token that made it.

It is off until you configure a token, and it needs the **server library**: a
local folder or in-browser library lives on your device, where nothing outside
that browser can reach it.

```bash
# in .env, next to compose.yaml; make the secret with: openssl rand -base64 32
DECKLE_SERVER_LIBRARY=true
DECKLE_API_TOKENS=hermes:rw:PASTE-A-SECRET-HERE
```

```bash
docker compose up -d
TOKEN=PASTE-A-SECRET-HERE
curl -H "Authorization: Bearer $TOKEN" http://localhost:8080/api/v1/health
```

Tokens are comma-separated. Each is either a bare secret (read-write) or
`name:scope:secret`, where scope is `r` or `rw`. Give every consumer its own, so
one can be revoked without disturbing the rest, and use `r` for anything that
only reads — a read-only token gets `403` on any write.

```bash
DECKLE_API_TOKENS=hermes:rw:SECRET_ONE,dashboard:r:SECRET_TWO
```

Every deployment publishes its own OpenAPI 3.1 description, so most agent
frameworks can generate tools from it rather than having them written by hand:

```bash
curl -H "Authorization: Bearer $TOKEN" http://localhost:8080/api/v1/openapi.json
```

The calls that matter most:

```bash
# 1. Find the relevant notes (ranked, with snippets)
curl -H "Authorization: Bearer $TOKEN" \
  "http://localhost:8080/api/v1/search?q=latency+budget&limit=5"

# 2. Read one in full
curl -H "Authorization: Bearer $TOKEN" \
  "http://localhost:8080/api/v1/notes/Projects/idea.md"

# 3. Write what you learned back
curl -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -X POST http://localhost:8080/api/v1/notes \
  -d '{"title":"Latency review","folder":"Projects","content":"# Latency review\n\n…"}'

# 4. Store a file, saying what it is
curl -H "Authorization: Bearer $TOKEN" -T report.pdf \
  "http://localhost:8080/api/v1/files/Projects/Acme/report.pdf?message=final%20report"
```

### Endpoints

| Method | Path | What it does |
| --- | --- | --- |
| `GET` | `/health` | Liveness, the Deckle version, and which library is served |
| `GET` | `/openapi.json` | This API's OpenAPI 3.1 description |
| `GET` | `/notes` | List notes (`folder`, `limit`, `offset`, `sort`, `include_content`) |
| `POST` | `/notes` | Create a note; collisions get a numbered name rather than overwriting |
| `GET` | `/notes/{path}` | Read a note (`?format=markdown` for the raw file) |
| `PUT` | `/notes/{path}` | Create or replace a note |
| `PATCH` | `/notes/{path}` | `append` / `prepend` / `content`, or rename and move |
| `DELETE` | `/notes/{path}` | To the recycle bin (`?permanent=true` to erase) |
| `GET` | `/search` | BM25-ranked search over notes and documents, with snippets (`q`, `limit`, `folder`, `kind`) |
| `GET` | `/files` | List notes and files, newest first (`folder`, `kind`, `recursive`, `limit`, `offset`) |
| `GET` | `/files/{path}` | Download any file (`?meta=true` for its details) |
| `PUT` | `/files/{path}` | Store any file from the raw body; a replaced file goes to the bin (`overwrite`, `message`) |
| `DELETE` | `/files/{path}` | To the recycle bin (`?permanent=true` to erase) |
| `GET` | `/activity` | What agents changed, newest first (`since`, `project`, `actor`, `path`, `limit`) |
| `GET` `POST` | `/briefs` | List briefs, most pressing first (`status`, `project`, `agent`), or queue one |
| `GET` | `/briefs/detail` | One brief, with instructions, run log and the project's shared context (`id`) |
| `POST` | `/briefs/claim` | Take the next brief for this token, or none |
| `POST` | `/briefs/progress` `/briefs/ask` `/briefs/complete` | Report progress, ask a question, or hand a brief back for review |
| `PUT` | `/briefs/output` | Deliver a file into a brief you hold (`brief`, `name`, `message`) |
| `GET` | `/agents` | Each token's last request, last check for work, and current brief |
| `POST` | `/mcp` | The MCP server — see [Connecting an agent](#connecting-an-agent) |
| `GET` | `/folders` | The folder tree, with its notes and files |
| `POST` | `/folders` | Create a folder, including missing parents |
| `DELETE` | `/folders/{path}` | Delete a folder; everything in it goes to the recycle bin |
| `POST` | `/import` | Create up to 1000 notes in one call |
| `GET` | `/export` | The whole library as a ZIP (`?include_hidden=true` for a full backup) |
| `GET` `POST` | `/tasks` | List (`filter=inbox\|today\|upcoming\|overdue\|completed`) or add |
| `GET` `PATCH` `DELETE` | `/tasks/{id}` | Read, edit, complete or bin a task |
| `GET` `POST` | `/projects` | Task-planner projects (for knowledge-base projects, see MCP or `/folders`) |
| `GET` `POST` | `/bookmarks` | List and save bookmarks |
| `GET` `PATCH` `DELETE` | `/bookmarks/{id}` | Read, edit or delete a bookmark |
| `GET` `POST` | `/collections` | Bookmark collections |
| `GET` | `/history` | Version snapshots (`?path=` for one note) |
| `GET` | `/history/{snapshot}` | Read a snapshot's content |
| `POST` | `/history/{snapshot}/restore` | Restore a snapshot over its note |
| `GET` | `/trash` | What is in the recycle bin |
| `POST` | `/trash/{trashName}/restore` | Restore a deleted note or file |
| `DELETE` | `/trash/{trashName}` | Erase one recycle-bin item |

Paths are library-relative with `/` separators — `Projects/idea.md` — and for
`/notes` the `.md` is added if you leave it off. Hidden dot folders are reserved
by Deckle and rejected; `.trash`, `.history` and `.deckle` have their own
endpoints instead. In `/folders` trees, notes are `kind: "file"` and every other
file is `kind: "asset"`.
Errors are always `{ "error": { "code": …, "message": … } }` with a matching
HTTP status.

### Endpoints

| Method | Path | What it does |
| --- | --- | --- |
| `GET` | `/health` | Liveness, the Deckle version, and which library is served |
| `GET` | `/openapi.json` | This API's OpenAPI 3.1 description |
| `GET` | `/notes` | List notes (`folder`, `limit`, `offset`, `sort`, `include_content`) |
| `POST` | `/notes` | Create a note; collisions get a numbered name rather than overwriting |
| `GET` | `/notes/{path}` | Read a note (`?format=markdown` for the raw file) |
| `PUT` | `/notes/{path}` | Create or replace a note |
| `PATCH` | `/notes/{path}` | `append` / `prepend` / `content`, or rename and move |
| `DELETE` | `/notes/{path}` | To the recycle bin (`?permanent=true` to erase) |
| `GET` | `/search` | BM25-ranked search over notes and documents, with snippets (`q`, `limit`, `folder`, `kind`) |
| `GET` | `/files` | List notes and files, newest first (`folder`, `kind`, `recursive`, `limit`, `offset`) |
| `GET` | `/files/{path}` | Download any file (`?meta=true` for its details) |
| `PUT` | `/files/{path}` | Store any file from the raw body; a replaced file goes to the bin (`overwrite`, `message`) |
| `DELETE` | `/files/{path}` | To the recycle bin (`?permanent=true` to erase) |
| `GET` | `/activity` | What agents changed, newest first (`since`, `project`, `actor`, `path`, `limit`) |
| `GET` `POST` | `/briefs` | List briefs, most pressing first (`status`, `project`, `agent`), or queue one |
| `GET` | `/briefs/detail` | One brief, with instructions, run log and the project's shared context (`id`) |
| `POST` | `/briefs/claim` | Take the next brief for this token, or none |
| `POST` | `/briefs/progress` `/briefs/ask` `/briefs/complete` | Report progress, ask a question, or hand a brief back for review |
| `PUT` | `/briefs/output` | Deliver a file into a brief you hold (`brief`, `name`, `message`) |
| `GET` | `/agents` | Each token's last request, last check for work, and current brief |
| `POST` | `/mcp` | The MCP server — see [Connecting an agent](#connecting-an-agent) |
| `GET` | `/folders` | The folder tree, with its notes and files |
| `POST` | `/folders` | Create a folder, including missing parents |
| `DELETE` | `/folders/{path}` | Delete a folder; everything in it goes to the recycle bin |
| `POST` | `/import` | Create up to 1000 notes in one call |
| `GET` | `/export` | The whole library as a ZIP (`?include_hidden=true` for a full backup) |
| `GET` `POST` | `/tasks` | List (`filter=inbox\|today\|upcoming\|overdue\|completed`) or add |
| `GET` `PATCH` `DELETE` | `/tasks/{id}` | Read, edit, complete or bin a task |
| `GET` `POST` | `/projects` | Task-planner projects (for knowledge-base projects, see MCP or `/folders`) |
| `GET` `POST` | `/bookmarks` | List and save bookmarks |
| `GET` `PATCH` `DELETE` | `/bookmarks/{id}` | Read, edit or delete a bookmark |
| `GET` `POST` | `/collections` | Bookmark collections |
| `GET` | `/history` | Version snapshots (`?path=` for one note) |
| `GET` | `/history/{snapshot}` | Read a snapshot's content |
| `POST` | `/history/{snapshot}/restore` | Restore a snapshot over its note |
| `GET` | `/trash` | What is in the recycle bin |
| `POST` | `/trash/{trashName}/restore` | Restore a deleted note or file |
| `DELETE` | `/trash/{trashName}` | Erase one recycle-bin item |

Paths are library-relative with `/` separators — `Projects/idea.md` — and for
`/notes` the `.md` is added if you leave it off. Hidden dot folders are reserved
by Deckle and rejected; `.trash`, `.history` and `.deckle` have their own
endpoints instead. In `/folders` trees, notes are `kind: "file"` and every other
file is `kind: "asset"`.
Errors are always `{ "error": { "code": …, "message": … } }` with a matching
HTTP status.

# Configuration

[← Back to the README](../README.md)

## Variables

These only matter when the server library is enabled, except the two `DECKLE_UMAMI_*` ones. Set them in a `.env` file
next to `compose.yaml`; [`.env.example`](../.env.example) is a commented template.

| Variable | Default | What it does |
| --- | --- | --- |
| `DECKLE_SERVER_LIBRARY` | *(off)* | `true` enables the server library |
| `DECKLE_PASSWORD` | *(none)* | Password for the library. **Blank means no password at all** |
| `DECKLE_ALLOWED_HOSTS` | *(none)* | Without a password, the host names the library answers to besides localhost and IP addresses — comma-separated, `.example.com` for a whole domain, `*` for any. See [Security](security.md) |
| `DECKLE_LIBRARY_NAME` | `My Notes` | Name shown in the app |
| `DECKLE_SESSION_SECRET` | *(random)* | Fixed cookie-signing key, so restarts don't sign everyone out |
| `DECKLE_SESSION_TTL_DAYS` | `30` | How long a sign-in lasts |
| `DECKLE_TRUST_PROXY` | *(none)* | `true` behind a reverse proxy (a number for a chain of them), so sign-in throttling sees real client addresses |
| `DECKLE_LIBRARY_DIR` | `/data` | Where the notes live inside the container |
| `DECKLE_STATE_DIR` | `<library>/.deckle-state` | A folder Deckle keeps to itself, never served. Empty since 3.0 — see [Upgrading from 2.x](upgrading.md#upgrading-from-2x) |
| `DECKLE_API_TOKENS` | *(none)* | Bearer tokens for the [API and MCP server](api.md). Blank leaves both switched off |
| `DECKLE_API_CORS_ORIGINS` | *(none)* | Origins allowed to call `/api/v1` from a browser |
| `DECKLE_MAX_FILE_MB` | `100` | The largest single file the library accepts |
| `DECKLE_PROJECTS_DIR` | `Projects` | The folder projects live in |
| `DECKLE_BRIEF_LEASE_MINUTES` | `30` | How long an agent may go without reporting progress on a brief before it goes back in the queue |
| `DECKLE_UMAMI_SCRIPT_URL` | *(none)* | Address of a [Umami](https://umami.is) tracker script, e.g. `https://analytics.example.com/script.js`. See [Analytics](#analytics) |
| `DECKLE_UMAMI_WEBSITE_ID` | *(none)* | The website's ID in that Umami. Set both or neither |
| `TZ` | *(UTC)* | Time zone for the activity feed and project logs, e.g. `Europe/London` |
| `DECKLE_PORT` | `8080` | Host port (compose only) |

The bundled `compose.yaml` passes on only the variables it lists. To set
`DECKLE_SESSION_TTL_DAYS`, `DECKLE_STATE_DIR` or `DECKLE_BRIEF_LEASE_MINUTES`,
add the variable under `environment:` there; putting it in `.env` alone has no
effect.

Everything else — theme, palette — is set in the app itself.

## Analytics

Deckle can report page views to a [Umami](https://umami.is) server you run. In
Umami, add a website for Deckle's address and copy its website ID from the
website's settings. Then set both of these and restart:

```bash
DECKLE_UMAMI_SCRIPT_URL=https://analytics.example.com/script.js
DECKLE_UMAMI_WEBSITE_ID=94db1cb1-74f4-4a40-ad6c-962362670409
```

Use the tracker address Umami shows in its tracking code. If you renamed the
script with `TRACKER_SCRIPT_NAME`, or serve Umami under a path, give that
address. The server adds the tracker to the page and lets the page load it and
send events to that one origin. The startup log says
`Umami analytics on: …` when it is working. Setting only one of the two
variables, or a malformed value, stops the server with a message saying which.

Umami sees a page view each time the app is opened or reloaded, with the
visitor's browser, device, country and referrer. It sees no note names or
content: the app's address stays `/` and its title stays "Deckle" whatever note
is open. The query string and hash are excluded as well. Visits that happen
offline from the installed app are not counted.

The tracker is code from another server running in a page that can read and
write your whole library, so point it only at a Umami you control. See
[Security](security.md).

## Image tags

Set `DECKLE_IMAGE` in `.env` to choose how far each `docker compose pull` moves you:

| Tag | What you get |
| --- | --- |
| `:latest` | The newest release. The default |
| `:4` | Newest `4.x` — fixes and new features, never a breaking change |
| `:4.0` | Newest `4.0.x` — fixes only |
| `:4.0.0` | Exactly that release. Never moves, so a rollback is a one-line edit |
| `:edge` | The tip of `main`, unreleased. For trying things, not for deployments |

See [Upgrading](upgrading.md) before crossing a major version.

## Without Compose

The image itself ships with the server library **off**, so the first command
serves the app alone and keeps notes on your device:

```bash
docker run -d --name deckle -p 8080:8080 --restart unless-stopped \
  ghcr.io/authortom/deckle:latest

# ...or with a server library:
docker run -d --name deckle -p 8080:8080 --restart unless-stopped \
  -e DECKLE_SERVER_LIBRARY=true -e DECKLE_PASSWORD=a-long-passphrase \
  -v nib-vault:/data \
  ghcr.io/authortom/deckle:latest
```

To build the image yourself rather than pull it, uncomment the `build:` block in
`compose.yaml` and run `docker compose up -d --build`.

## Backing up

The quickest route is in the app: choose **Export library as ZIP** from the
settings button at the bottom of the sidebar. You can include the recycle bin and
version history. This works for every kind of library, including one kept in the
browser.

The API can do the same unattended:

```bash
curl -H "Authorization: Bearer $TOKEN" -OJ \
  "http://localhost:8080/api/v1/export?include_hidden=true"
```

Otherwise your notes are just files:

```bash
docker run --rm -v nib-vault:/data -v "$PWD:/out" \
  alpine tar czf /out/deckle-backup.tar.gz -C /data .
```

That includes the hidden `.deckle` (tasks, bookmarks, the activity log),
`.history` and `.trash` folders, so it is a complete library. Or mount a host directory instead of the
named volume (`./notes:/data`, which must be writable by uid 1000) and point
your editor or existing backup tool straight at it.

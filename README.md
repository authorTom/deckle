<div align="center">

<img src="public/deckle.svg" width="72" alt="">

# Deckle

**A self-hosted knowledge base for you and your AI agents.**

[Website](https://deckle.redacre.net/) ·
[Quick start](#quick-start) ·
[Connect an agent](#connect-an-agent) ·
[Documentation](#documentation) ·
[Changelog](CHANGELOG.md)

</div>

![Deckle's Agents tab, with a brief waiting for an answer and another ready for review, beside a note of findings with a chart](docs/screenshots/agents.png)

AI agents produce reports, spreadsheets and research that get lost when the chat
ends. Deckle gives that work a home you own. Your agent saves to it over MCP, you
review what changed, and you can write your own notes alongside.

Everything is stored as ordinary files. There is no account to create, and no AI
inside Deckle: you bring your own agent.

## What you can do

- **Hand work to an agent.** Write a brief, follow its progress, then approve the
  result or ask for changes.
- **See every change.** Agent edits are listed by name, can be compared line by
  line, and can be undone.
- **Keep any file.** PDFs, Word, Excel, PowerPoint, images and code open beside
  your notes.
- **Write in Markdown.** Live formatting, a `/` menu, `[[wikilinks]]`, backlinks
  and version history.
- **Plan and save.** Tasks with due dates and repeats, plus bookmarks with comments.
- **Use it anywhere.** Desktop, tablet or phone, in light or dark mode.

[See all features →](docs/features.md)

| Review what agents changed | Open the files they saved |
| --- | --- |
| ![The Activity feed in dark mode, listing an agent's changes to review](docs/screenshots/activity.png) | ![A spreadsheet open in Deckle, showing which agent saved it and why](docs/screenshots/files.png) |
| **Write in live Markdown** | **Plan your week** |
| ![A Markdown note with tabs, a folder tree and backlinks](docs/screenshots/editor.png) | ![The task planner's Upcoming view, with a week strip and due dates](docs/screenshots/tasks.png) |

<details>
<summary><b>More screenshots</b>: projects, bookmarks and the command palette</summary>

| Projects | Bookmarks |
| --- | --- |
| ![The Projects panel, showing a project's status, summary and tags](docs/screenshots/projects.png) | ![Bookmarks in coloured collections, with one open to show its comment](docs/screenshots/bookmarks.png) |
| **Command palette** | |
| ![The command palette in dark mode](docs/screenshots/palette.png) | |

</details>

## Quick start

You need [Docker](https://docs.docker.com/get-docker/).

```bash
curl -O https://raw.githubusercontent.com/authorTom/deckle/main/compose.yaml
echo "DECKLE_PASSWORD=choose-a-long-passphrase" > .env
docker compose up -d
```

Open **<http://localhost:8080>**, choose **On this server** and enter your password.

To update, run `docker compose pull && docker compose up -d`.

> [!NOTE]
> This page describes the latest code. Briefs, the review queue, the `/` menu and
> the new design are not in a numbered release yet. To try them now, add
> `DECKLE_IMAGE=ghcr.io/authortom/deckle:edge` to `.env`.

> [!IMPORTANT]
> Without a password, anyone who can reach the port can read and change your
> notes. Use HTTPS if Deckle is reachable from other machines. See
> [Security](docs/security.md).

**Prefer not to use a server?** Deckle can also keep notes in a folder on your
computer or in your browser's private storage, but agents can't reach those.
[Compare the options](docs/features.md#where-notes-are-stored).

## Connect an agent

1. Generate a secret with `openssl rand -base64 32`.
2. Add it to `.env`, named after your agent, then run `docker compose up -d`:

   ```bash
   DECKLE_API_TOKENS=hermes:rw:YOUR-SECRET
   ```

3. Point any MCP client at `http://localhost:8080/api/v1/mcp`, with the header
   `Authorization: Bearer YOUR-SECRET`.

For example, with Claude Code (name its token `claude-code`):

```bash
claude mcp add --transport http deckle http://localhost:8080/api/v1/mcp \
  --header "Authorization: Bearer YOUR-SECRET"
```

A `rw` token can change anything in the library. Use `r` for read-only access.

Using Hermes? Follow the [Hermes guide](integrations/hermes/README.md), which
includes a ready-made skill and a scheduled job for picking up briefs.

## Documentation

| Guide | What's in it |
| --- | --- |
| [Features](docs/features.md) | Everything Deckle does, storage options, keyboard shortcuts |
| [Configuration](docs/configuration.md) | Settings, image tags, running without Compose, backups |
| [Security](docs/security.md) | Passwords, tokens, reverse proxies, HTTPS |
| [API and MCP](docs/api.md) | Connecting agents and scripts, REST endpoints |
| [Hermes](integrations/hermes/README.md) | Step-by-step agent setup |
| [Upgrading](docs/upgrading.md) | Moving from 2.x or Nib, and what version numbers mean |
| [Development](docs/development.md) | Running from source, tests, how the code is organised |

## Development

```bash
npm install
npm run dev    # http://localhost:5173
npm test
```

Deckle is built with React, TypeScript, Vite and TipTap. Its server is plain Node
with no dependencies. See the [development guide](docs/development.md).

## Licence

[MIT](LICENSE)

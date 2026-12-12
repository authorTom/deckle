# Upgrading and versions

[← Back to the README](../README.md)

```bash
docker compose pull && docker compose up -d
```

Check the [changelog](../CHANGELOG.md) first when the major version changes.

## Upgrading from 2.x

Deckle 3 removes the AI assistant. Nothing in your library changes: the notes
the assistant wrote are ordinary notes, and its own folders — `.deckle/memory/`
and `.deckle/runs/` — stay where they are until you delete them.

**If you used a password-protected server library, your AI provider's API key
is still on the volume**, in `.deckle-state/assistant.json`. Deckle goes on
refusing to serve that folder, but no longer reads it. Delete the file, and
revoke the key with the provider if you have no other use for it:

```bash
docker compose exec deckle rm /data/.deckle-state/assistant.json
```

To stay on 2.x for now, set `DECKLE_IMAGE=ghcr.io/authortom/deckle:2`.

## Upgrading from before the rename

This app was called Nib, and its configuration was named `NIB_*` — `NIB_PASSWORD`,
`NIB_SERVER_VAULT`, and so on. Those names are still read, so pulling a new image
over an existing `.env` keeps working, and the server logs which deprecated names
it honoured at startup. Rename them at your convenience — they are still read in
3.x, and dropping them will be a major release of its own, announced in the
changelog.

Two things deliberately keep their old names, because changing them would move
data rather than rename it:

- The Docker volume is still `nib-vault`. Renaming it in `compose.yaml` would
  create a new, empty volume and serve an empty library while your notes sat in
  the old one. To rename it, migrate the contents yourself first.
- Tasks and bookmarks moved from `.nib/` to `.deckle/` inside your library.
  Deckle reads the old folder when the new one is empty and writes to the new one
  from then on, so nothing is lost. The leftover `.nib/` is a stale copy you can
  delete once you have saved a change.

## Versioning

Deckle follows [Semantic Versioning](https://semver.org). The number exists to
answer one question before you pull: **do I need to read anything first?**

- **Major** (`1.4.2` → `2.0.0`) — something you depend on changed. A removed or
  incompatibly changed `/api/v1` endpoint, a configuration name dropped rather
  than aliased, a library layout an older Deckle can no longer read, a storage
  backend or browser no longer supported, or a change to the container's volume
  path or port. If an upgrade needs you to do something, it is a major.
- **Minor** (`1.4.2` → `1.5.0`) — new things; your deployment keeps working
  untouched. New endpoints and fields, new configuration with safe defaults, new
  features and UI.
- **Patch** (`1.4.2` → `1.4.3`) — bug fixes, performance, accessibility, docs,
  and security fixes that need no configuration change.

A redesign is not a breaking change. What is promised is the API, the
configuration names, the on-disk layout and the shape of the deployment —
not that the app looks the same.

Three numbers move independently, and it's worth knowing which is which:

| Number | Where you see it | Moves when |
| --- | --- | --- |
| The app's version | *About Deckle* in the app (also the `?` sheet), the startup log, `GET /api/v1/health` | Every release |
| The API version | The `/api/v1` path itself | Only when the API contract breaks |
| Data-format versions | `version` inside `.deckle/tasks.json` and `bookmarks.json` | Only when that file's shape changes |

So a 2.0.0 does not renumber your task file, and a new task-file format does not
force a major — each says only what it is about.

Every release is in the [changelog](../CHANGELOG.md), and on
[Releases](https://github.com/authorTom/deckle/releases).

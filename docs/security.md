# Security

[← Back to the README](../README.md)

Relevant when you enable the server library.

- **One library, one password.** Deckle has no user accounts, so everyone who signs
  in shares the same notes.
- **A blank `DECKLE_PASSWORD` means no protection.** Anyone who can reach the port
  can read and write every note. That is only reasonable behind a VPN,
  Tailscale, or a reverse proxy that authenticates — the server logs a warning
  at startup when it happens.
- **Without a password, the library answers only hosts it knows.** A web page
  you visit could otherwise point its own domain at your Deckle (DNS rebinding)
  and read your notes from inside your network. So with no password, library
  requests must be addressed to `localhost`, an IP address, or a name listed in
  `DECKLE_ALLOWED_HOSTS` — set it if you reach Deckle by name, such as
  `notes.example.com` or `.your-tailnet.ts.net`. A password makes this
  unnecessary, and it is not applied then.
- **How signing in works.** The password is checked in constant time and
  exchanged for a signed, `HttpOnly`, `SameSite=Strict` session cookie — it
  isn't stored in the browser and isn't sent again after sign-in. Repeated
  failures from one address are throttled (10 per 15 minutes). Sessions last
  `DECKLE_SESSION_TTL_DAYS`; if one expires while the app is open, Deckle returns to
  the unlock screen rather than failing saves silently. Changing
  `DECKLE_PASSWORD` signs every session out.
- **Behind a reverse proxy, set `DECKLE_TRUST_PROXY=true`.** Throttling counts
  failures per client address. Without the setting Deckle uses the address that
  connected — which, behind Caddy or nginx, is the proxy for everyone — and
  ignores `X-Forwarded-For`, because any client can write that header and would
  otherwise dodge the throttle by naming a new address on every guess. With it,
  only the entries your proxy appended are believed.
- **The page runs only its own scripts.** Every response carries a
  Content-Security-Policy with `script-src 'self'` and `connect-src 'self'`, so
  script that reaches the page by any route — a note, a file an agent saved, a
  bookmark, a dependency bug — cannot run, and the page talks to nothing but
  this server. The one exception is opt-in: with
  [Umami analytics](configuration.md#analytics) configured, that Umami's origin
  may also serve a script and receive its beacon. Its operator can then run code
  in the page, so point it only at a Umami you run yourself.
- **Stored files are shown, never run.** The app previews images, PDFs, audio
  and video from blob URLs it creates itself, typed by extension and never
  sniffed; everything else — an HTML page an agent saved included — is shown as
  text or offered as a download. `/api/v1/files` serves every file as an
  attachment with `nosniff` and a `sandbox` policy.
- **API tokens are passwords.** A read-write token can read, rewrite and delete
  every note and file, over REST or MCP. Give each consumer its own so one can
  be revoked alone — its name is how the Activity feed identifies it — and start
  anything new on a read-only (`r`) token until its behaviour looks sane.
  Rotating means editing `DECKLE_API_TOKENS` and restarting; there is no token
  store to clean up. Failed attempts are throttled (20 per 15 minutes).
- **MCP refuses browser pages it wasn't told about.** A request to
  `/api/v1/mcp` carrying an `Origin` header is refused unless
  `DECKLE_API_CORS_ORIGINS` names it, as the MCP specification asks.
- **Keep secrets out of the library.** Anything in it can be read by whoever
  holds a token, and travels in exports and backups. The Hermes skill tells the
  agent never to store credentials, and the push script refuses `.env` files,
  private keys and credential files, but nothing inspects what an agent writes
  through `save_file`.
- **The API and the app share a library, not a login.** `/api/v1` ignores the
  session cookie and accepts only `Authorization: Bearer`. A browser never
  attaches that header on its own, so there is no CSRF surface and a stolen
  session cookie cannot reach the API.
- **Agent edits are as recoverable as yours.** Deleting through the API or MCP
  moves the note or file to the same recycle bin; overwriting a note snapshots
  the replaced version into the same history; replacing any other file moves the
  old copy to the bin — so a bad agent run is undone from the app's own dialogs
  rather than from a backup. Every such change is in the Activity feed, named.
- **There are no per-folder permissions.** A read-write token reaches the whole
  library, including notes you wrote yourself. If an agent should only ever
  write in one place, give it a library of its own.

> **HTTPS matters in production.** The File System Access API and OPFS require a
> secure context — `http://localhost` is fine for local use, but anything served
> from another host must sit behind TLS (Caddy, Traefik, or nginx with
> certificates), or the local library features won't be available. The server
> library works without a secure context, but sends your password and session
> cookie in the clear, so it needs TLS just as much. The cookie is marked
> `Secure` automatically when the request arrives over HTTPS.

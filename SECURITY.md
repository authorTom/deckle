# Security policy

## Reporting a vulnerability

Please report security problems privately, not in a public issue. Use
GitHub's **Report a vulnerability** button on the
[Security tab](https://github.com/authorTom/deckle/security/advisories/new).

Include the version you are running (it is printed in the startup log), how Deckle is configured (server library, password, API tokens,
reverse proxy) and the steps to reproduce. You should hear back within a week.

## Supported versions

Fixes go into the newest release only. Run `:latest`, or the current major
tag (for example `:3`), to receive them. See [Upgrading](docs/upgrading.md#versioning) for
what each image tag tracks.

## Running Deckle safely

Passwords, API tokens, reverse proxies and HTTPS are covered in
[docs/security.md](docs/security.md).

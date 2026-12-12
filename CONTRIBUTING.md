# Contributing to Deckle

Thanks for your interest. Bug reports, ideas and pull requests are all welcome.

## Reporting bugs and ideas

Open an [issue](https://github.com/authorTom/deckle/issues/new/choose) using
one of the templates. For anything security-related, follow
[SECURITY.md](SECURITY.md) instead.

## Making a change

1. For anything larger than a small fix, open an issue first so we can agree
   the approach before you spend time on it.
2. Set up the project as described in the
   [development guide](docs/development.md). You need Node 22.
3. Work on a branch, and keep each pull request to one change.
4. Before opening the pull request, run:

   ```bash
   npm test
   npm run build
   ```

5. If users would notice the change, add a line to `CHANGELOG.md` under
   *Unreleased*, written for someone deciding whether to upgrade.

## Code style

Follow the style of the surrounding code (2-space indent, no semicolons in
TypeScript, single quotes). The `.editorconfig` covers the basics. The server
in `server/` uses Node built-ins only, so please don't add runtime
dependencies there.

## Licence

By contributing, you agree that your contributions are licensed under the
[MIT Licence](LICENSE).

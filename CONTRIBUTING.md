# Contributing to Prime Linux

Thanks for looking. Prime is a public beta with one maintainer, so small, focused contributions are the easiest to accept.

## Report a problem or suggest something

- **A bug:** open a [bug report](https://github.com/Sean-Morrissey/prime-linux/issues/new?template=bug_report.yml). Say what you did, what you expected and what happened. `prime-about` prints the version.
- **An idea:** open a [feature request](https://github.com/Sean-Morrissey/prime-linux/issues/new?template=feature_request.yml).
- **A security problem:** don't open an issue. Follow [SECURITY.md](SECURITY.md).

Remove names, network names and home-folder paths from logs and screenshots before you post them.

## Change the code

1. Fork the repository and make a branch from `main`.
2. Keep one change per pull request. A fix comes with a test that fails without it.
3. Write for the person using the computer: plain words, no terminal needed for everyday tasks, and never a button that reports success before the change is real.
4. Nothing that only works on one computer: no home-folder paths, user names, or fixed device and sensor numbers in `install.sh`, `boot.sh`, `layer/` or `os/arch/`. `tests/check-portable.sh` checks this.
5. Open the pull request and fill in the template. `main` takes changes only through pull requests with passing checks.

## Names in commits and tags

Git records a name and an email address in every commit (author and committer), every annotated tag (tagger) and every `Co-Authored-By:` or `Signed-off-by:` line. These are public once pushed. A first name alone is fine; a full name or a personal email address is not.

- `tests/check-identity-metadata.py` checks these fields and passes only identities on [tools/approved-identities.txt](tools/approved-identities.txt). Each line is `Name <email>`, or `<email>` to accept any name with that address. Anything else fails, with the commit or tag and the field named. The offending value is shown cut down to two characters and a length, so the test log doesn't repeat it.
- On the maintainer's machine it also checks every name against the private patterns that `tests/check-portable.sh` uses. In the release gate it may not skip that check.
- Published and signed history can't be changed, so it checks commits after the one in [tools/identity-baseline.txt](tools/identity-baseline.txt). `PRIME_IDENTITY_RANGE=A..B` checks another range. `--all` reports unapproved identities across all history without failing.

Use your GitHub no-reply address before you commit. Find it under GitHub **Settings > Emails** ("Keep my email addresses private"). It looks like `12345+username@users.noreply.github.com`. Then set it for this repository:

```sh
git config user.name "Your first name or handle"
git config user.email "12345+username@users.noreply.github.com"
git config user.email   # check it
```

If a pull request brings a new identity, the maintainer decides whether to add it to the list.

## Run the tests safely

The test suites install, change and remove desktop settings. **Don't run them against your own home folder.**

- `tools/run-gate.sh` runs the release gate. Each suite gets a throwaway home folder, and the clean install runs in a container (needs Docker).
- `tests/install-in-container.sh` runs the installer and uninstaller in a fresh Arch container.
- `tests/vm/` has the real-boot virtual machine tests. See its README.
- GitHub runs the same checks on every pull request that changes code.

If you run a single suite by hand, give it its own `HOME` the way `tools/run-gate.sh` does.

## How changes are reviewed

Prime is built with AI coding agents under human direction ([how Prime is built](README.md#how-prime-is-built)). You are welcome to use AI tools for a contribution. You are responsible for what you submit: read it, run it and say in the pull request how it was tested.

The maintainer makes the merge and release decisions. Releases are signed tags; see [docs/RELEASE.md](docs/RELEASE.md).

## Licence

Prime Linux is under the [MIT License](LICENSE). By contributing you agree that your contribution is under the same licence.

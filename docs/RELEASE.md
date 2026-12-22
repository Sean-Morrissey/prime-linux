# Releasing Prime Linux

Prime Linux (the install-script layer) is released from git. A user's copy
lives at `~/.local/share/prime-linux` and `prime-update` moves it forward, so
"a release" is a commit that every user's `git pull` lands on.

## Versions

`YEAR.MONTH.N` — e.g. `2026.10.0`, `2026.10.1`. Calendar versions because the
base (CachyOS) is rolling; the number says how fresh it is, not how compatible.
A tag is `v2026.10.0`, signed, with the changelog section as its message.
`prime-about` shows `git describe --tags`, so users see `v2026.10.0` (or
`v2026.10.0-3-gabc123` between releases).

## Channels

| Channel | Branch | Who | How it moves |
|---|---|---|---|
| **stable** | `stable` | everyone (the default) | fast-forwarded to a release tag, never to anything untagged |
| **stable-managed** | `stable-managed` | enrolled devices | signed with the managed channel key |
| **edge** | `main` | testers, the team | every merged PR |
| **dev** | any feature branch | developers | anything |

`install.sh` and `boot.sh` install signed releases only. `boot.sh` gets `stable`
unless `PRIME_REF` names another branch; for `main` or a feature branch both
need `PRIME_ALLOW_DEVELOPMENT=1`. A release tag checked out by itself lands on
`stable`. `prime-update` follows the checked-out branch. To move an installed
computer from `main` to `stable`, install a stable release that is newer than
its copy over it ([Install](INSTALL.md#install-the-release)). Don't use `git switch
stable` for this: when `stable` is older, it takes Prime back in time.

### Staged rollout, once `stable` has real users

`stable` fast-forwarding to a tag is instant and total: every machine on that
channel gets the new tag the next time `prime-update` runs, with no gradient
between "nobody has it" and "everybody has it." That's fine for a handful of
people the owner knows personally; it stops being fine once "ask the owner on
Discord" isn't how most users would find out something's wrong. Before that
point, a cheap staged rollout — no new infrastructure, just discipline:

1. Tag the release as normal, but don't fast-forward `stable` yet. Let the
   owner's own machine and `edge` users run the tag for a few days first (this
   is exactly what `edge` already is).
2. Fast-forward `stable` only after that soak period is clean — no new
   `prime-doctor` failures, no rollback events logged from anyone running the
   tag.
3. If the user base outgrows "the owner would notice," the next cheap step is
   a percentage-of-machines gate in `prime-update` itself (hash the machine ID,
   fast-forward to the new tag only once that hash falls under a published
   rollout percentage that climbs over a few days) — not needed yet, worth
   having the shape in mind before it is.

## What "releasable" means — the gate

All of these, on the commit being tagged:

1. `tests/install-in-container.sh` — ALL PASSED (install + uninstall on a clean Arch container).
2. `tests/vm/run.sh all` — real CachyOS ISO (newest, checksum-verified) → minimal
   install → `install.sh` over SSH → reboot into Hyprland → session checks pass →
   screenshot reviewed by a human → `prime-uninstall` leaves no Prime files.
3. Every package in `os/arch/packages.txt` exists in the official repos
   (`pacman -Si`, also checked by the container build).
4. Migrations: a machine on the **previous tag** updated with `prime-update`
   ends up identical to a fresh install (`prime-migrate --pending` prints none,
   `Hyprland --verify-config` clean). Run it in the VM: install the old tag,
   then `git pull` + `prime-update --prime`.
5. `docs/USER-GUIDE.md` matches the shortcuts (Super+/ list) and menu.
6. No personal data: `tests/check-install.sh`'s "no trace of the author's machine".

### Running the gate

```bash
PRIME_LEGACY_BASE_REPO=~/Projects/prime-linux tools/run-gate.sh
```

`tools/run-gate.sh` runs every suite in the gate groups of
`docs/audits/phase1-close/tests.tsv`, each in a throwaway `HOME` (or, for the
`*-in-container.sh` suites, in throwaway docker containers; without docker those
fail). It refuses a group whose row count differs from the count it expects, and
a suite that skipped the author scan. `PRIME_LEGACY_BASE_REPO` names a clone of
the archived history that still has the signed `v2026.10.0` tag; with it the
three `v2026.10.0` recovery scenarios run, without it they are reported as
skipped. The summary says which.

The suites read the working tree, not `HEAD`, so a full run refuses a tree where
`git status --porcelain` prints anything. `--allow-dirty` runs it anyway for
development: the summary says `DIRTY`, the last line is `gate DIRTY failed=…`
instead of `gate failed=0`, and it exits 3 when nothing failed. Every run prints
the commit and whether the tree was clean, and writes both as the first row of
`summary.tsv`.

Evidence goes to a fresh `/tmp/prime-gate.XXXX`: one log per suite and
`summary.tsv` (suite, exit, pass, fail, skip, seconds; the counts come from
`tools/gate-log-counts.py` and are evidence, the exit status decides). The last
lines print the number of suites, the failed ones and every suite that printed a
SKIP line: a skip is never a pass, so read each of those logs before signing.
`tools/run-gate.sh tests/x.sh …` runs only those suites in the same sandbox, for
development; it is not a gate result.

A new suite goes in a gate group in `tests.tsv` (and the group's count in
`run-gate.sh`), or in the table below with the reason. `tests/check-gate-registry.sh`
fails when a `tests/check-*` file is in neither.

### Suites not in the gate

| Suite | Why it is not in the gate |
|---|---|
| `tests/check-install.sh` | Runs inside the clean-install container, twice (two accounts): `tests/install-in-container.sh` |
| `tests/check-uninstall.sh` | Runs inside the clean-install container after the install: `tests/install-in-container.sh` |
| `tests/check-second-account.sh` | A helper for the second account in `tests/install-in-container.sh` |
| `tests/check-packs.sh` | Changes the account it runs in; runs only inside `tests/packs-in-container.sh` |
| `tests/check-desktop-upgrade.sh` | Needs a disposable account and key; runs inside `tests/recovery-in-container.sh` |
| `tests/check-static.py` | Part of `tests/check-static.sh`, which runs it |
| `tests/check-graphical-install.py` | A helper: `tests/check-release-signing.sh` builds the signed releases and calls it |

## Release artifacts

```bash
tools/build-release.sh 2026.12.3-rc.6 /path/to/empty/folder
tools/build-release.sh --from v2026.12.3-rc.5 2026.12.3-rc.6 /path/to/empty/folder
```

Built from the committed `HEAD` only: a checkout with uncommitted or untracked
files is refused (`--allow-dirty` is for testing, and still leaves those changes
out), `tools/check-distribution.py` must pass, and the folder must be new or empty
and outside the checkout. Nothing is signed.

| File | What it is |
|---|---|
| `prime-core-VERSION.tar.gz` | Portable Core (`tools/package-core.sh`; the list is `CORE_ARCHIVE` in `layer/lib/prime_core_files.py`). Unpacks to `prime-<commit>/` |
| `prime-addons-VERSION.tar.gz` | The official add-on collection (`ADDONS_ARCHIVE`), into the same `prime-<commit>/` folder; `prime-core addon install-collection` checks it against `SHA256SUMS` |
| `prime-addon-toolkit-VERSION.tar.gz` | For add-on developers, beyond Core: the guides (`docs/ADDON-DEVELOPMENT.md`, `CORE.md`, `PACKS.md`, `COMPATIBILITY.md`, `CONTEXT-ACTIONS.md`), the manifest schema, the examples and the `layer/addons/_lib` shell helpers. Core itself holds the commands and templates |
| `prime-desktop-VERSION.tar.gz` | The Prime desktop tree as installed, in `prime-linux/`: everything except the test suites (`tests/e2e` stays for `prime-doctor --tests`), `tools/`, `.github/` and `docs/audits/`. For reading and offline reference: `install.sh` and `prime-update` work on a git checkout |
| `prime-desktop-VERSION.bundle` | The installable and updatable form: a git bundle of the release history with the signed `vVERSION` tag and the earlier release tags. Before the tag exists it carries `HEAD` only, with a warning, and cannot pass the signed-update check |
| `prime-desktop-VERSION-from-TAG.bundle` | With `--from TAG`: only the history since `TAG` (needs a checkout that has it), like the rc.5 upgrade bundle |
| `prime-linux-VERSION-source.tar.gz` | The complete source, `git archive` of the commit |
| `INSTALL.md`, `RECOVERY.md` | Copied from `docs/` when the commit has them; a warning says when one is missing |
| `SHA256SUMS-uncompressed` | The SHA-256 of each `.tar.gz` after decompressing it, listed as `NAME.tar`. It does not depend on zlib, so someone who rebuilds an archive on another computer compares against this (docs/INSTALL.md). `SHA256SUMS` covers it, so the signature does too |
| `SHA256SUMS` | Every file above |

The tarballs are `git archive` output, so the same commit gives the same
uncompressed tar anywhere, and the same `.tar.gz` bytes only with the same git and
zlib: zlib and zlib-ng compress differently (backlog D98). That never affects
checking a download against `SHA256SUMS`; a rebuild is compared by its
uncompressed stream (`gzip -dc FILE | sha256sum`) against the download or
`SHA256SUMS-uncompressed`. A bundle's bytes depend on the
repository it was made from, so check a bundle with `git bundle verify` and its
signed tag, not by rebuilding it. The bundle carries the commit history, so the
identities on commits up to rc.5 travel with it (see the changelog's known
limitations). `tests/check-release-artifacts.sh` (gate group `rc6`) builds twice
and compares (compressed bytes and uncompressed tar, and a `package-core.sh` rebuild
against `SHA256SUMS-uncompressed`), checks every archive's members, layout and personal details, and runs
the packaged Core from its archive outside the checkout.

### Signing the artifacts (owner)

In the release checkout, on the exact commit that passed the gate, with the
identity checks from **Signing** below done first:

```bash
git status --porcelain                     # must print nothing
tools/release-sign.sh v2026.12.3-rc.6      # signs the tag on HEAD with the changelog section, then verifies it
tools/release-sign.sh --verify v2026.12.3-rc.6
out=$(mktemp -d)/v2026.12.3-rc.6
tools/build-release.sh --from v2026.12.3-rc.5 2026.12.3-rc.6 "$out"   # after signing: the bundle carries the tag
fpr=$(gpg --show-keys --with-colons layer/system/release/release-keys.asc | awk -F: '/^fpr:/ {print $10; exit}')
gpg --local-user "$fpr" --armor --detach-sign --output "$out/SHA256SUMS.asc" "$out/SHA256SUMS"
gpg --verify "$out/SHA256SUMS.asc" "$out/SHA256SUMS"
(cd "$out" && sha256sum -c SHA256SUMS)
```

Anyone can then check a download with the published key:
`gpg --verify SHA256SUMS.asc SHA256SUMS && sha256sum -c --ignore-missing SHA256SUMS`.
`SHA256SUMS.asc` is made after `SHA256SUMS`, so it is not listed in it. Build into
a new folder after signing: a build from before the tag has a `HEAD`-only bundle and
a different `SHA256SUMS`.

## Preparing a public beta

Start from the last trusted public stable commit in a separate checkout. Carry
over reviewed changes and migrations. Public stable and managed releases have
separate histories and signing keys. Keep the existing public key on public
stable. Never replace it with a key from a development checkout to pass a test.

Run the release checks above on the candidate. The release owner can then sign
the exact revision with `tools/release-sign.sh`. Before promoting the tag, run
the read-only delivery check from a trusted checkout. Set `TRUSTED_STABLE` to
the full commit ID recorded from the previously authenticated public release.
Check the remote branch is still at that revision. The script uses local refs.

```bash
tools/check-beta.sh /path/to/release-checkout "$TRUSTED_STABLE" "$CANDIDATE_TAG"
```

The candidate must be a strict descendant of that commit. Its exact tag must
verify against the previous key file and the one packaged for new users.
The check also inspects the graphical entry points without executing downloaded
code. It does not test installation, update migrations, archive authenticity
or hardware. Keep stable unchanged until all checks pass. Promote only by
fast-forward and retain the previously tested versions and their compatibility records.

### Recovering desktop code after an upgrade

Run `bash tests/check-desktop-upgrade.sh` from a clean candidate checkout
with the published `v2026.10.0` tag available. The test verifies the public
baseline, then uses a disposable key on a local origin. It changes a dock
default and restores the tested code through a newer signed commit. It also
checks preference restoration and rejection of an unsigned follow-up.

On Hyprland 0.57, going straight back to `v2026.10.0` leaves the migrated
Lua configuration pointing to a missing file. Keep the Lua loader and
current trust checks when preparing a recovery release. Revert the faulty
change on a descendant of stable, verify the resulting tree, and test it
against migrated accounts before signing and staging the new tag through
the normal release process. Never rewind the public branch.

For a settings-only problem, use **Settings → About & Help → Restore desktop
settings**. The copy labelled **before-desktop-upgrade** contains the earlier
preferences. **Undo the last change made here** brings back the settings
saved just before restoration. Package snapshots and desktop preferences
have separate recovery paths.

## Changing the layout of users' files — migrations

Anything that changes a file **the user owns** (seeded files, `~/.config/...`)
needs a migration, because seeds are only copied once:

```bash
cat > layer/migrations/$(date +%s).sh <<'EOF'
#!/usr/bin/env bash
# one line saying what this changes (shown during prime-update)
...  # must be safe to run twice; runs as the user, never root
EOF
```

`prime-migrate` runs pending ones in order after `prime-update` pulls; done ones
are listed in `~/.config/prime/migrations`. A new install marks all of them done.
Test it the way gate 4 says. Files in `layer/default/` don't need migrations —
they're replaced on update.

## Installing a development build

Testers can install the unsigned code in `main`:

```bash
git clone https://github.com/sean-morrissey/prime-linux.git /tmp/prime
PRIME_ALLOW_DEVELOPMENT=1 bash /tmp/prime/install.sh
```

`install.sh` copies itself into `~/.local/share/prime-linux` with `origin` set to
the GitHub address, so `prime-update` follows `main` there, unsigned. This is not
the way in for users: they get [Install](INSTALL.md#install-the-release). Never
publish a line that pipes `boot.sh` from the internet into a shell: the script
itself is not signed.

## Signing

Release tags are signed with GnuPG (`git tag -s`). GnuPG is already on every
Arch/CachyOS machine — pacman itself uses it — so checking needs nothing extra
(in particular, no SSH package: Prime never installs an SSH server).

- **What is checked.** On `stable` and `stable-managed`, `prime-update` fetches, then runs
  `layer/bin/prime-release-verify` before moving: the new version must be a
  commit carrying a `v*` tag signed by a key in
  `layer/system/release/release-keys.asc` — **the copy already on that
  computer**, read before the update is applied, loaded into a throwaway keyring
  that holds nothing else (a key in the person's own keyring can't vouch). An
  untagged commit pushed to `stable`, a tag signed by any other key, an update
  that ships its own key file, or a damaged key file are all refused, and the
  computer stays exactly as it was ("didn't install the new Prime Linux: it
  isn't signed by Prime's release key").
- **Where trust starts.** At install time (trust on first use): the key file a
  computer is installed with decides every later update, and a new key can only
  arrive inside an update the old key signed. The install commands in the README,
  `docs/INSTALL.md` and the user guide compare the tag's signature with the
  published fingerprint before `install.sh` runs. `install.sh` then checks the
  tag again: with the key already on the computer when Prime is installed there
  on a signed channel, otherwise with the key in the download itself.
- **Other channels.** `main`, `edge` and feature branches are for testers and
  follow the branch unsigned (`PRIME_REQUIRE_SIGNED=1` checks them too).
- **Missing trust file.** Stable and explicitly signed updates stop if the
  trusted key is missing, empty or unreadable. Restore it from a trusted release
  before trying again.

Owner, once:

```bash
tools/release-sign.sh --new-key          # ed25519 signing key (passphrase!) → release-keys.asc
git add layer/system/release/release-keys.asc && git commit -m "release: Prime's release key" && git push
gpg --export-secret-keys --armor > prime-release-secret.asc   # → offline backup, then delete this file
```

For every subsequent release, use the signed candidate procedure above.

Before signing any tag, check who the tag will name, in the checkout you will
sign from:

```bash
git config user.name; git config user.email      # must print the project identity: Prime Linux and its
                                                 # GitHub no-reply address (tools/approved-identities.txt)
git config --global user.email                   # a test once overwrote this (backlog D65)
fpr=$(gpg --show-keys --with-colons layer/system/release/release-keys.asc | awk -F: '/^fpr:/ {print $10; exit}')
gpg --list-keys --with-colons "$fpr" | awk -F: '$1 == "uid" {print $10}'
                                                 # one of these must carry that same no-reply address
```

If the no-reply address is not a UID on the release key yet, add it once in your
own keyring and give GitHub the re-exported public key:

```bash
gpg --quick-add-uid "$fpr" "Prime Linux <$(git config user.email)>"
gpg --list-keys --with-colons "$fpr" | awk -F: '$1 == "uid" {print $10}'   # now lists the no-reply address
gpg --armor --export "$fpr"                      # paste into GitHub → Settings → SSH and GPG keys (replace the old copy)
```

The shipped `layer/system/release/release-keys.asc` does **not** need to change
and must not be re-exported for this: installed computers verify a release by
the key's fingerprint, not by its UIDs, and adding a UID keeps the fingerprint.
So the release commit that passed the gate stays frozen; nothing is committed
for this step. Only GitHub needs the updated key, before the tag is pushed, or
the tag shows "Unverified" there.

A tagger email that isn't on the release key and verified on GitHub makes the
tag show "Unverified" there, even though `prime-release-verify` accepts it.
`tests/check-identity-metadata.py` (gate group `rc6`) refuses any commit, tag or
trailer identity after the rc.5 baseline that is not on
`tools/approved-identities.txt`. Keep the manual check until D65 is fixed.
`tools/release-sign.sh --verify TAG` checks the requested tag against the
checkout's keys. The beta check additionally tests the previous public keys.

Rotating the key: add the new public key to `release-keys.asc` in a release
signed by the old one; drop the old key one release later.
`tests/check-release-signing.sh` holds all of this (forged, unsigned, untagged,
self-keyed and damaged-key updates are refused).

## Graphical setup archive

From a clean, trusted release checkout, package only the launcher, verifier and
public key. Keep the executable bit and relative paths.

```bash
tar -czf prime-setup.tar.gz --transform='s|^|Prime Setup/|' \
  'Install Prime Linux' layer/bin/prime-release-verify layer/system/release/release-keys.asc
```

Authenticate this archive through the release distribution process. It supplies
the initial trust key. A signature check on the downloaded desktop cannot
authenticate the launcher itself. The launcher fetches the stable branch into
a disposable folder and checks its signed tag before checkout. It does not run
setup from the working tree or use an unsigned fallback.

Before distribution run the signing and setup-window suites. On a fresh CachyOS
account test cancellation, password retry, package installation, the login session,
update timer, Welcome, and signing back into the previous desktop. Confirm that the
stable release includes the graphical installer and the strict key check. Keep
the preview unpublished until these checks pass.

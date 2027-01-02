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
| `tests/check-workspace-drop.py` | Runs inside `tests/check-hypr-lua.sh` with the dock and window tests |
| `tests/check-static.py` | Part of `tests/check-static.sh`, which runs it |
| `tests/check-graphical-install.py` | A helper: `tests/check-release-signing.sh` builds the signed releases and calls it |

## Release artifacts

```bash
tools/build-release.sh 2026.12.3-rc.9 /path/to/empty/folder
tools/build-release.sh --from v2026.12.3-rc.8 2026.12.3-rc.9 /path/to/empty/folder
```

Built from the committed `HEAD` only: a checkout with uncommitted or untracked
files is refused (`--allow-dirty` is for testing, and still leaves those changes
out), `tools/check-distribution.py` must pass, and the folder must be new or empty
and outside the checkout. Nothing is signed.

| File | What it is |
|---|---|
| **prime-core-VERSION.pyz** | Single-file Core preview for Python 3.10 or newer with check, status, plan and open |
| **prime-planner-VERSION.html** | Offline app planner generated from the same catalogue |
| **prime-release-keys.asc** | Copy of the committed public verification material for portable users. Check the signer fingerprint independently |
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

### Signing the artifacts (Sean, in person)

An agent may prepare the commit, run the gate, build a trial set and check the
result. Sean types the commands below himself ([Who signs](#who-signs)). In the
release checkout, on the exact commit that passed the gate, with the
identity checks from **Signing** below done first:

```bash
git status --porcelain                     # must print nothing
export PRIME_RELEASE_UID='Prime Linux release key 2 <release@prime-linux.invalid>'   # the current key's name
tools/release-sign.sh v2026.12.3-rc.9      # shows the commit, asks you to type a sentence and the passphrase, signs, verifies
tools/release-sign.sh --verify v2026.12.3-rc.9
out=$(mktemp -d)/v2026.12.3-rc.9
tools/build-release.sh --from v2026.12.3-rc.8 2026.12.3-rc.9 "$out"   # after signing: the bundle carries the tag
fpr=$(gpg --show-keys --with-colons layer/system/release/release-keys.asc | awk -F: '/^fpr:/ {print $10; exit}')
gpg --pinentry-mode ask --local-user "$fpr" --armor --detach-sign --output "$out/SHA256SUMS.asc" "$out/SHA256SUMS"
gpgconf --reload gpg-agent                 # forget the passphrase again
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

Run the release checks above on the candidate. Sean can then sign the exact
revision with `tools/release-sign.sh`. Before promoting the tag, run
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

**Signing history.** The previous key's passphrase was lost on December 22, 2026.
Nobody can sign with that key (`9E04 CC6D CD67 F5DC 95FE  CB86 54BB D887 7226 7D63`) while the
passphrase stays lost. The locked key file still exists, so the key was removed from
`release-keys.asc`. It signed the releases up to v2026.12.3-rc.6. v2026.12.3-rc.7 and later are signed with
the new key (`0AE7 A676 C46F 21B8 7249  6E1C 16B2 F32C 7FC8 B7F5`). Each installed computer
[moves to it by hand, once](INSTALL.md#moving-a-computer-to-the-new-release-key).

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
  arrive inside an update the old key signed, or when the person moves the computer
  by hand: `install.sh --trust-new-key=FINGERPRINT` accepts only a release signed by
  exactly the key whose fingerprint they typed. A subkey of that key doesn't count,
  so sign with the primary key. Two things a tester can do on purpose switch this
  protection off: `PRIME_ALLOW_DEVELOPMENT=1` in front of `install.sh` or `boot.sh`,
  and `PRIME_RELEASE_KEYS=…` in front of `prime-update` or `boot.sh`. The install commands in the README,
  `docs/INSTALL.md` and the user guide compare the tag's signature with the
  published fingerprint before `install.sh` runs. `install.sh` then checks the
  tag again: with the key already on the computer when Prime is installed there
  on a signed channel, otherwise with the key in the download itself.
  In `install.sh`, `PRIME_RELEASE_KEYS` can't replace the key already on the computer.
- **Other channels.** `main`, `edge` and feature branches are for testers and
  follow the branch unsigned (`PRIME_REQUIRE_SIGNED=1` checks them too).
- **Missing trust file.** Stable and explicitly signed updates stop if the
  trusted key is missing, empty or unreadable. Restore it from a trusted release
  before trying again.

### Who signs

**Only Sean authorises a signature, and only Sean runs it**, in a terminal he
opened himself, for one exact commit. AI agents and automation prepare the
commit, run the gate, build, and verify signatures. They never run the signing
commands, never see the passphrase, and never hold, export or replace the key.
Being told to sign isn't an exception: the agent hands over the commands instead.

That is the rule from now on. It wasn't always the practice: v2026.12.3-rc.6
was signed by an AI agent, once, on Sean's one-off instruction. Its signature is
valid, and it was made with the release key of that time, the previous one.

What enforces it:

- `tools/release-sign.sh` is the only script here that signs or makes a key
  (`tools/make-release.sh` goes through it). It refuses without a terminal, or when
  a known AI agent or CI started it. It shows the commit and makes you type
  `sign TAG COMMIT`. It has no way to take the passphrase from an argument,
  variable or file, refuses a key with no passphrase, and makes GnuPG forget the
  passphrase before and after, so each tag needs it typed again.
- `tests/check-signing-governance.sh` checks all of that.

What it can't do: a program running in your account can fake a terminal or call
`gpg` directly. The passphrase is the real lock. Never give it to an agent, never
put it in a file, and don't tick "save in password manager" in the passphrase
window. Keeping the key only on a USB stick, off the computer where agents run,
is safer still.

### Back up the key

Sean does this, once, and again after any key change. The export stays locked
with the passphrase. Write it straight to a USB stick, never into a checkout.
Change `USB` to your stick:

```bash
bash                                       # the lines below are for bash
USB=/run/media/$USER/KEYS
FPR=$(gpg --show-keys --with-colons ~/.local/share/prime-linux/layer/system/release/release-keys.asc | awk -F: '/^fpr:/ {print $10; exit}')
gpg --armor --export-secret-keys "$FPR" > "$USB/prime-release-secret.asc"
cp ~/.gnupg/openpgp-revocs.d/"$FPR".rev "$USB/"     # the certificate that declares the key dead
gpgconf --reload gpg-agent; sync
```

Right after making a new key, the installed copy still lists the old one: use the
fingerprint `--new-key` printed as `FPR` instead, and in the first rehearsal below
the `release-keys.asc` in the release checkout as `PUB`.

Make a second stick and keep it somewhere else. Keep the passphrase on paper,
apart from both sticks: a backup without it is useless. Then do the first
rehearsal below.

### Test a new key, and record where it is kept

Sean does this on the day the key is made, before anything is signed with it. It
signs one word and throws the result away. Use the fingerprint `--new-key` printed:

```bash
gpgconf --reload gpg-agent                 # forget the passphrase typed a moment ago
echo test | gpg --pinentry-mode ask --local-user FINGERPRINT --clearsign > /dev/null && echo "PASSPHRASE OK"
```

It must ask for the passphrase, and you type it from the paper, not from memory. If it
doesn't ask, the key has no passphrase or something saved it: put that right first.
Then write in the work log where both papers and both sticks are, and the date of
the test. Never write the passphrase there. Nobody had written down where the
previous key's passphrase was.

### Changing to a new key

Computers trust the keys in the `release-keys.asc` they already have. `boot.sh`
has no fingerprint in it and checks no signature: it trusts GitHub over HTTPS. The
graphical setup archive carries its own copy of the key file.

A planned change, with the old key safe:

1. Make the new key under its own name:
   `PRIME_RELEASE_UID='Prime Linux release key 2 <release@prime-linux.invalid>' tools/release-sign.sh --new-key`.
   It is added to `release-keys.asc` beside the old one. The next key gets the next
   number. [Test it and record where it is kept](#test-a-new-key-and-record-where-it-is-kept),
   and back it up.
2. Release that, signed with the **old** key. Computers that install it trust both.
3. Sign later releases with the new key (the same `PRIME_RELEASE_UID=…` in front
   of `tools/release-sign.sh`). A computer that missed step 2 refuses them, so for
   a few months also put a second tag, such as `v2027.1.0-oldkey`, signed with the
   old key, on the same commit. One trusted tag is enough.
4. When the old key is no longer needed, remove it from `release-keys.asc`.
5. With step 2, change the fingerprint everywhere it is printed: `README.md`,
   `SECURITY.md`, `docs/INSTALL.md`, `docs/USER-GUIDE.md`,
   `layer/system/release/README.md`, the release notes and newageorg.dev. Search for
   the first eight characters, with and without the space in the middle. Lines about
   earlier releases keep the old one and say so. Rebuild the graphical setup archive, and give
   GitHub the new public key.

### If the key is lost or stolen

**The computer is gone, but there is a backup.** On a clean computer:
`gpg --import prime-release-secret.asc`. If someone else could have the old
computer, treat the key as stolen.

**Lost: no backup, or the passphrase is forgotten.** Nobody can sign with it while
it stays lost, so nobody is in danger now, but installed computers will refuse every later release and
stay on their last version. No update can fix that, and nobody should be told to
switch checking off.

1. Stop releasing. Make a new key under a new name, so that it can't be confused
   with the lost one (the next key gets the next number):
   `PRIME_RELEASE_UID='Prime Linux release key 2 <release@prime-linux.invalid>' tools/release-sign.sh --new-key`.
2. [Test it and record where it is kept](#test-a-new-key-and-record-where-it-is-kept),
   and [back it up](#back-up-the-key).
3. Replace the old key in `release-keys.asc`, so that only the new one is trusted:
   `gpg --export --armor FINGERPRINT > layer/system/release/release-keys.asc`. Change
   the printed fingerprints as for a planned change.
4. Sign with the same `PRIME_RELEASE_UID=…` in front of `tools/release-sign.sh`:
   without it the tool looks for the first key. `tools/check-beta.sh` refuses this one
   release, because it also asks for the lost key's signature. For this release only,
   put `--lost-key=` and the lost key's fingerprint at the end. It leaves out that one
   check, says so, and keeps all the others. Never use it for a stolen key.
5. Publish the new fingerprint in the README, in a GitHub security advisory, and
   somewhere outside GitHub that people already know is yours (newageorg.dev).
6. Each person compares the fingerprint, then moves their computer by hand, once:
   [Moving a computer to the new release key](INSTALL.md#moving-a-computer-to-the-new-release-key).
   Their files and settings stay. `tests/check-key-move.sh` tests those steps.

**Stolen, or you aren't sure.** Someone could sign a fake release. To deliver it
they would also need the GitHub repository.

1. Lock the repository first: change the GitHub password, check two-factor
   sign-in, remove unknown sessions, tokens and SSH keys. Check that `stable`
   and the release tags are where you left them.
2. Publish a security advisory: what happened, since when, and to stop updating
   until the fix is announced.
3. Make a new key on a clean computer, under a new name as in step 1 for a lost key.
   [Test it and record where it is kept](#test-a-new-key-and-record-where-it-is-kept). In `release-keys.asc`, **replace** the old
   key with the new one and change the printed fingerprints.
4. Sign that one release with the old key, for the last time. Computers that
   install it stop trusting the stolen key. `tools/release-sign.sh` makes the tag
   and then says **refused**, because this checkout no longer lists the old key,
   and `tools/check-beta.sh` refuses for the same reason. Check it against the old
   key file instead:

   ```bash
   git show HEAD~1:layer/system/release/release-keys.asc > /tmp/old-keys.asc    # from before the change
   PRIME_REQUIRE_SIGNED=1 PRIME_RELEASE_KEYS=/tmp/old-keys.asc layer/bin/prime-release-verify . HEAD TAG
   ```
5. Sign everything after it with the new key only. A computer that missed step 4
   must be moved by hand, as for a lost key. Don't use the second-tag
   trick here: it would keep the stolen key alive.
6. Publish the old key's revocation: delete the `:` GnuPG puts in front of
   `-----BEGIN` in a copy of `FPR.rev`, `gpg --import` that copy, export the public
   key and give it to GitHub. Prime computers don't look revocations up; only
   step 4 protects them.

### Rehearse the recovery

**1. Does the backup work?** Sean does this after each backup and once a year. It
uses a throwaway keyring and signs only a scratch file.

```bash
bash
USB=/run/media/$USER/KEYS
PUB=~/.local/share/prime-linux/layer/system/release/release-keys.asc
T=$(mktemp -d); mkdir -m 700 "$T/new" "$T/check"
gpg --homedir "$T/new" --import "$USB/prime-release-secret.asc"      # asks for the passphrase
echo rehearsal > "$T/note"
gpg --homedir "$T/new" --armor --detach-sign "$T/note"
gpg --homedir "$T/check" --import "$PUB"
gpg --homedir "$T/check" --verify "$T/note.asc" "$T/note"            # must say "Good signature"
gpgconf --homedir "$T/new" --kill all; gpgconf --homedir "$T/check" --kill all
rm -rf "$T"; exit
```

A warning that the key isn't certified is normal here. **Good signature** means
the stick and your passphrase can sign for Prime.

**2. Do the key changes work?** `bash tests/check-signing-governance.sh` plays
through a planned change, a computer that missed it, a stolen key and a lost key,
with throwaway keys and the real verifier. An agent can run it.

**3. On a whole computer**, before the first real key change: in a throwaway
virtual machine with the previous release, using throwaway keys, install the
release that adds the second key, then one signed only by it, and confirm that a
release signed by neither is refused. This hasn't been done yet.

Write the date and result of each rehearsal in the release's audit notes.

### Before signing a tag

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

`tests/check-release-signing.sh` checks the updater's side (forged, unsigned,
untagged, self-keyed and damaged-key updates are refused).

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

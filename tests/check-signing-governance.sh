#!/usr/bin/env bash
# tests/check-signing-governance.sh — signing a release is Sean's, in person.
# tools/release-sign.sh refuses without a terminal, a typed sentence and a passphrase
# typed fresh; the docs say who signs and don't claim more than is true; and the key
# rotation and recovery steps in docs/RELEASE.md work with the real verifier.
# Everything runs with throwaway keys in a throwaway GNUPGHOME.
#   bash tests/check-signing-governance.sh
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"; fail=0
unset CI CLAUDECODE CODEX_SANDBOX CURSOR_AGENT GEMINI_CLI GPG_TTY DISPLAY WAYLAND_DISPLAY
T="$(mktemp -d)"; trap 'gpgconf --homedir "$T/gpg" --kill all >/dev/null 2>&1; rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" XDG_CACHE_HOME="$T/home/.cache" XDG_DATA_HOME="$T/home/.local/share"
export XDG_RUNTIME_DIR="$T/run" GNUPGHOME="$T/gpg" GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"; mkdir -m 700 "$T/run" "$T/gpg"
ck() { if eval "$2" >"$T/out" 2>&1; then echo "  PASS  $1"; else echo "  FAIL  $1"; sed 's/^/          /' "$T/out" | tail -6; fail=$((fail+1)); fi; }
git config --global user.name t; git config --global user.email t@t.invalid
git config --global init.defaultBranch stable

# a stand-in for the passphrase window: answers "test-pass" and counts how often it was asked
cat > "$T/pinentry" <<EOS
#!/bin/sh
echo "OK"
while read -r c _; do case "\$c" in
    GETPIN) echo x >> "$T/asked"; echo "D test-pass"; echo "OK" ;;
    BYE) echo "OK"; exit 0 ;;
    *) echo "OK" ;;
esac; done
EOS
chmod +x "$T/pinentry"
printf 'pinentry-program %s\nallow-loopback-pinentry\n' "$T/pinentry" > "$T/gpg/gpg-agent.conf"
newkey() { gpg --batch --quiet --pinentry-mode loopback --passphrase "$2" --quick-generate-key "$1 <$1@test.invalid>" ed25519 sign never; }
newkey good test-pass; newkey next test-pass; newkey bare ''
pub() { gpg --export --armor "$1@test.invalid"; }

# runs a command on a pretend terminal and answers its question with $1
cat > "$T/run_tty.py" <<'EOS'
import os, pty, select, sys, time
answer, cmd = sys.argv[1], sys.argv[2:]
pid, fd = pty.fork()
if pid == 0:
    os.execvp(cmd[0], cmd)
seen, sent, end = b"", False, time.time() + 60
while time.time() < end:
    if select.select([fd], [], [], 1)[0]:
        try:
            data = os.read(fd, 4096)
        except OSError:
            break
        if not data:
            break
        seen += data
        if not sent and b"\n> " in seen:
            os.write(fd, answer.encode() + b"\n"); sent = True
else:
    os.kill(pid, 9)
sys.stdout.write(seen.decode(errors="replace"))
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]) & 255)
EOS

KEYS=layer/system/release/release-keys.asc
mkdir -p "$T/rs/tools" "$T/rs/layer/bin" "$T/rs/layer/system/release"; cd "$T/rs" || exit 1
cp "$REPO/tools/release-sign.sh" tools/; cp "$REPO/layer/bin/prime-release-verify" layer/bin/; pub good > "$KEYS"
printf '# Changelog\n\n## v9.9.9 - test\n\n### Heading kept\n\n- a line\n\n## v9.9.8\n\n- older\n' > CHANGELOG.md
git init -q; git add -A; git commit -qm one
export PRIME_RELEASE_UID="good <good@test.invalid>"
S="bash tools/release-sign.sh"
sentence() { echo "sign $1 $(git rev-parse HEAD | cut -c1-12)"; }
on_tty() { python3 "$T/run_tty.py" "$@"; }
# refused REASON CMD… : exit 4 for that reason, no tag, and the passphrase never asked for
refused() { local why="$1" rc; shift; "$@" > "$T/said" 2>&1; rc=$?; cat "$T/said"; [ $rc = 4 ] && grep -q "refused: .*$why" "$T/said" && notag; }
notag() { [ -z "$(git tag -l)" ] && [ ! -e "$T/asked" ]; }

echo "refusals"
ck "no terminal: refused, nothing signed" "refused 'interactive terminal' $S v9.9.9 </dev/null"
ck "the right sentence through a pipe is refused" "sentence v9.9.9 | refused 'interactive terminal' $S v9.9.9"
ck "a wrong sentence on a terminal is refused" "refused \"doesn't match\" on_tty yes $S v9.9.9"
ck "an empty answer is refused" "refused \"doesn't match\" on_tty '' $S v9.9.9"
for v in CI CLAUDECODE CODEX_SANDBOX CURSOR_AGENT GEMINI_CLI; do
    ck "refused when $v says an agent or automation started it" "$v=1 refused '$v is set' on_tty \"\$(sentence v9.9.9)\" $S v9.9.9"
done
ck "a passphrase argument is refused" "refused 'one tag and nothing else' on_tty \"\$(sentence v9.9.9)\" $S v9.9.9 --passphrase test-pass"
ck "making a key without a terminal is refused, the key file unchanged" \
   "PRIME_RELEASE_UID='new <new@test.invalid>' refused 'interactive terminal' $S --new-key </dev/null && ! gpg --list-secret-keys new@test.invalid && git diff --quiet"
ck "a key without a passphrase is refused" \
   "PRIME_RELEASE_UID='bare <bare@test.invalid>' refused 'no passphrase' on_tty \"\$(sentence v9.9.9)\" $S v9.9.9"

echo "signing in person (a pretend terminal and passphrase window)"
ck "the typed sentence and the passphrase sign the tag, and it verifies" "on_tty \"\$(sentence v9.9.9)\" $S v9.9.9 && $S --verify v9.9.9 </dev/null"
ck "the tag message keeps the ### headings, and only its own section" \
   "git tag -l --format='%(contents:body)' v9.9.9 | grep -x '### Heading kept' && ! git tag -l --format='%(contents)' v9.9.9 | grep older"
ck "the passphrase was asked for once" "[ \$(wc -l < $T/asked) = 1 ]"
on_tty "$(sentence v9.9.10)" $S v9.9.10 >/dev/null
ck "a second signing asks again: the first one isn't remembered" "[ \$(wc -l < $T/asked) = 2 ]"
printf 'pinentry-mode loopback\npassphrase-file %s\n' "$T/pass" > "$T/gpg/gpg.conf"; echo test-pass > "$T/pass"
on_tty "$(sentence v9.9.11)" $S v9.9.11 >/dev/null
ck "a passphrase file set up in gpg.conf is not used" "[ \$(wc -l < $T/asked) = 3 ]"
rm "$T/gpg/gpg.conf"

echo "one signing path"
# lines that sign or make keys, in shipped code and tools (comments and tests aside)
signers="$(cd "$REPO" && git grep -nE 'tag (-[a-z]* )*-s|--(detach-sign|clearsign|quick-generate-key|full-generate-key|export-secret-keys)|commit (-[a-z]* )*-S' \
    -- boot.sh install.sh tools layer backends files os .github Makefile | grep -vE '^[^:]+:[0-9]+: *#' | cut -d: -f1 | sort -u)"
ck "only tools/release-sign.sh signs or makes keys" "echo '$signers'; [ '$signers' = tools/release-sign.sh ]"
ck "tools/make-release.sh signs through it" "grep -q 'tools/release-sign.sh \"\$VERSION\"' $REPO/tools/make-release.sh"

echo "documents"
flat() { tr -s '\n ' ' ' < "$REPO/$1"; }
ck "no document says an agent has never signed" \
   "! (cd $REPO && for f in \$(git ls-files '*.md' '*.sh' | grep -v check-signing-governance); do tr -s '\n ' ' ' < \$f | grep -oiE \"(never (signed )?by an? (ai )?agent|signing is human-only|no (ai )?agent (has )?(ever )?signed)\" | sed \"s|^|\$f: |\"; done | grep .)"
for f in README.md SECURITY.md docs/RELEASE.md layer/system/release/README.md; do
    ck "$f says rc.6 was signed by an agent, and that only Sean signs now" \
       "flat $f | grep -E 'rc\.6[^.]* (signed|run) by an AI agent' && flat $f | grep -iE 'only (Sean|the maintainer)'"
done
ck "docs/RELEASE.md has backup, lost, stolen, rotation and rehearsal steps" \
   "(for h in 'Back up the key' 'If the key is lost or stolen' 'Changing to a new key' 'Rehearse the recovery'; do grep -qx \"### \$h\" $REPO/docs/RELEASE.md || { echo \"\$h\"; exit 1; }; done)"

echo "the rotation and recovery steps, with the real verifier"
V="$REPO/layer/bin/prime-release-verify"
rel() { echo "$1" > n; git add -A; git commit -qm "$1"; }
sign() { git -c gpg.format=openpgp tag -s -u "$1@test.invalid" "$2" -m "$2"; }
accepts() { PRIME_REQUIRE_SIGNED=1 PRIME_RELEASE_KEYS="$1" bash "$V" . HEAD; }
pub good > "$T/old.asc"; { pub good; pub next; } > "$T/both.asc"; pub next > "$T/new.asc"
cp "$T/both.asc" "$KEYS"; rel add; sign good v10.0.0
ck "planned change: computers take the release that adds the new key, signed by the old one" "accepts $T/old.asc"
rel later; sign next v10.0.1
ck "a computer that took it accepts the next release, signed by the new key" "accepts $T/both.asc"
ck "a computer that missed it refuses that release" "! accepts $T/old.asc"
sign good v10.0.1-oldkey
ck "a second tag by the old key on the same commit lets it catch up" "accepts $T/old.asc"
cp "$T/new.asc" "$KEYS"; rel drop; sign good v10.0.2
ck "stolen key: computers take the last old-key release that removes the old key" "accepts $T/old.asc"
rel thief; sign good v10.0.3
ck "after that, the stolen key is refused" "! accepts $T/new.asc"
rel lost; sign next v10.0.4
ck "lost key with no backup: installed computers refuse every new release" "! accepts $T/old.asc"
echo; [ $fail = 0 ] && echo "ALL PASSED" || echo "$fail FAILED"; exit $((fail > 0))

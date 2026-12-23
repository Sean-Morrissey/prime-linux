# Prime Linux release keys

`release-keys.asc` holds the public half of Prime's release signing key(s),
ASCII-armored (`gpg --export --armor`).

Current key (ed25519), for v2026.12.3-rc.7 and later:

    Prime Linux release key 2 <release@prime-linux.invalid>
    0AE7 A676 C46F 21B8 7249  6E1C 16B2 F32C 7FC8 B7F5

Previous key (ed25519, made 2026-10-03), for v2026.12.3-rc.6 and earlier:

    Prime Linux release key <release@prime-linux.invalid>
    9E04 CC6D CD67 F5DC 95FE  CB86 54BB D887 7226 7D63

Its passphrase was lost on December 22, 2026. Nobody can sign with it while that stays
lost, but the locked key file still exists, so it is no longer in this file. A computer
that trusts it is moved to the current key by hand, once: docs/INSTALL.md, "Moving a
computer to the new release key".

An earlier key (28E8 CC02 … D4FD 54FB, made 2026-10-02) was replaced before any
release was signed with it, so no computer ever trusted it.

Every computer keeps the copy it was installed with. An update on the `stable`
channel is installed only when its `v*` tag is signed by a key in THAT copy
(`layer/bin/prime-release-verify`) — so a new key can only arrive inside an
update an existing key signed, or by the move by hand, unless the person at the
computer deliberately switches the check off. GnuPG does the checking; it is already on every
Arch/CachyOS machine (pacman uses it), so nothing extra is installed.

Who signs: v2026.12.3-rc.6 was signed by an AI agent, once, on the maintainer's
instruction. From now on only the maintainer authorises and runs signing; agents
prepare and verify, and never touch the private key. Changing, losing or
replacing the key: docs/RELEASE.md → Signing.

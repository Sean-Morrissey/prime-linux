# Prime Linux release keys

`release-keys.asc` holds the public half of Prime's release signing key(s),
ASCII-armored (`gpg --export --armor`).

Current key (ed25519, made 2026-12-06, expires 2031-12-05):

    Prime Linux managed release <managed-release@prime-linux.invalid>
    66A4 F247 C9E6 BCAD B231  C24D F105 4FF4 C11B ACCD

Every computer keeps the copy it was installed with. An update on the `stable`
channel is installed only when its `v*` tag is signed by a key in THAT copy
(`layer/bin/prime-release-verify`) — so a new key can only arrive inside an
update an existing key signed. GnuPG does the checking; it is already on every
Arch/CachyOS machine (pacman uses it), so nothing extra is installed.
See docs/RELEASE.md → Signing.

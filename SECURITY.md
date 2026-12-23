# Security

## Report a vulnerability

Please report security problems privately. Don't open a public issue.

- **Preferred:** [report a vulnerability](https://github.com/Sean-Morrissey/prime-linux/security/advisories/new) through GitHub. Only the maintainer sees it.
- **Or email:** sean@newageorg.dev

Include the Prime version (`prime-about`), what you did, what happened, and what someone could do with it. Leave out passwords, keys and personal files.

Prime has one maintainer. You should get a reply within 7 days. Once a fix is released, the changelog credits you unless you ask it not to.

## What is covered

- The installer (`install.sh`, `boot.sh`) and everything under `layer/`.
- The update path: release signature checks, snapshots and recovery.
- Anything Prime runs with administrator rights.

Problems in CachyOS, Arch packages, Hyprland or other upstream software belong with those projects. If you aren't sure whose it is, report it here and it will be passed on.

## Supported versions

Only the latest release gets security fixes. Prime updates itself, so keeping updates on is the way to stay covered.

## Check a release

From v2026.12.3-rc.7 on, release tags are signed with Prime's new release key:

    0AE7 A676 C46F 21B8 7249  6E1C 16B2 F32C 7FC8 B7F5

The public key is in [`layer/system/release/release-keys.asc`](layer/system/release/release-keys.asc). Installed computers check this signature before accepting an update. To check a tag yourself from a clone:

    tools/release-sign.sh --verify v2026.12.3-rc.7

**The previous key.** Releases up to v2026.12.3-rc.6 were signed with `9E04 CC6D CD67 F5DC 95FE  CB86 54BB D887 7226 7D63`. Its passphrase was lost on December 22, 2026. Nobody can sign with it while the passphrase stays lost. The locked key file still exists on the maintainer's computer, so newer releases no longer trust that key. Computers that trust it refuse newer releases until they are [moved to the new key by hand, once](docs/INSTALL.md#moving-a-computer-to-the-new-release-key).

**Who signs.** v2026.12.3-rc.6 was signed by an AI agent, once, on the maintainer's instruction. From now on only the maintainer authorises and runs signing. Agents prepare releases and check signatures. If the key is ever lost or stolen, the steps are in [Releasing Prime Linux](docs/RELEASE.md#if-the-key-is-lost-or-stolen), and a stolen key is announced as a security advisory on GitHub.

GitHub may show these tags as "Unverified". The release key is not tied to a GitHub account, so GitHub can't match it. The check above is the one that counts.

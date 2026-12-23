# Draft: GitHub security advisory about the release key

Not published. For the maintainer to read, change and publish on GitHub once the new
key exists and v2026.12.3-rc.7 is signed with it. Check first that every line under
"What we changed" is true by then.

| Field | Value |
| --- | --- |
| Title | Prime's release key was replaced: move each computer by hand once |
| Ecosystem / package | Other / prime-linux |
| Affected versions | v2026.12.3-rc.6 and earlier |
| Patched versions | v2026.12.3-rc.7 |
| Severity | Low (no known way to attack; computers stop getting Prime updates) |
| CVE | None requested |

## Text

### What happened

The passphrase of the key that signs Prime Linux releases was lost on December 22,
2026. The key was not stolen, as far as we know. Nobody can sign with it while
the passphrase stays lost, and that includes us. The locked key file still exists on
the maintainer's computer, so new releases no longer trust that key.

New releases, starting with v2026.12.3-rc.7, are signed with a new key.

### Who is affected

Every computer with the complete Prime desktop, v2026.12.3-rc.6 or earlier. That
includes v2026.12.2. These computers trust only the previous key, so they refuse
every new release of Prime and stay on the version they have. When a new release
is on their channel, **Update everything** stops with "Prime couldn't verify this
release" before it updates the system. Automatic system updates carry on.

Prime Core and the add-ons are not affected: they have no updater.

### What to do

Move each computer to the new key by hand, once. Your files and settings stay.

The new key's fingerprint is:

    0AE7 A676 C46F 21B8 7249  6E1C 16B2 F32C 7FC8 B7F5

The README on Prime's GitHub page and newageorg.dev must show the same one. If they
don't, stop and tell us. Then follow
[Moving a computer to the new release key](https://github.com/sean-morrissey/prime-linux/blob/v2026.12.3-rc.7/docs/INSTALL.md#moving-a-computer-to-the-new-release-key).

Don't follow advice to switch the signature check off. It isn't needed.

The previous key's fingerprint was:

    9E04 CC6D CD67 F5DC 95FE  CB86 54BB D887 7226 7D63

### What we changed

- The new key was tested on the day it was made, and where its passphrase and
  backups are kept is written down.
- The steps for a lost key now include that.
- Moving a computer to a new key works only with a fingerprint the person typed,
  and refuses anything that doesn't match it.

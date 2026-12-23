# Prime Linux

Prime Linux is a customizable Hyprland desktop for CachyOS from New Age Organization LLC.
You keep your CachyOS kernel, packages, hardware support and original desktop.

**Public beta — v2026.12.2, signed public release (MIT).** Prime is verified on stock CachyOS in a VM and on physical hardware (login, Wi-Fi, audio, GPU, sleep/wake, lock/unlock, reboot, title bars), including an existing-machine upgrade and snapshot recovery. It is still a beta: back up first, and keep your original desktop available on the login screen.

**The release key changed on December 23, 2026.** The passphrase of the previous key was lost on December 22, 2026. Nobody can sign with that key while the passphrase stays lost, and it was not stolen as far as we know. Releases from v2026.12.3-rc.7 on are signed with the new Prime release key. Its fingerprint is:

```text
0AE7 A676 C46F 21B8 7249  6E1C 16B2 F32C 7FC8 B7F5
```

A computer that already has Prime trusts only the previous key, so it refuses newer releases until it is [moved to the new key by hand, once](https://github.com/Sean-Morrissey/prime-linux/blob/v2026.12.3-rc.7/docs/INSTALL.md#moving-a-computer-to-the-new-release-key). Files and settings stay. The previous key's fingerprint was `9E04 CC6D CD67 F5DC 95FE  CB86 54BB D887 7226 7D63`; it signed v2026.12.2 and the release candidates up to v2026.12.3-rc.6.

## Screenshots

| Desktop | Login |
|---|---|
| ![The Prime desktop with its top bar](docs/screenshots/desktop.png) | ![The Prime login screen](docs/screenshots/login.png) |

| Settings · Home | Settings · Appearance | Settings · Privacy & Security |
|---|---|---|
| ![Settings home page](docs/screenshots/settings-home.png) | ![Appearance page with modes, accents and wallpapers](docs/screenshots/settings-appearance.png) | ![Privacy & Security page with the safety check](docs/screenshots/settings-security.png) |

Taken in test virtual machines with a made-up account. More, page by page, in the [Settings audit folder](docs/audits/phase2-settings/).

## Install

1. Install stock CachyOS (https://cachyos.org/).
2. Install the newest signed version, the release candidate [v2026.12.3-rc.7](https://github.com/Sean-Morrissey/prime-linux/releases/tag/v2026.12.3-rc.7), by the steps under [A release candidate, from its bundle](https://github.com/Sean-Morrissey/prime-linux/blob/v2026.12.3-rc.7/docs/INSTALL.md#a-release-candidate-from-its-bundle). The commands under "Install the release" on that page stop safely for now, because the `stable` channel still holds v2026.12.2. The steps check the release signature against the fingerprint above before the installer starts. Don't run an installer from a copy you haven't checked.
3. Reboot and choose Prime on login screen.

Release notes: https://github.com/Sean-Morrissey/prime-linux/releases
Changes: CHANGELOG.md.

## Everyday use

- **Super+Space** finds apps, settings and files. Offline suggestions use the local app and settings lists. Search works without an AI account.
- **Super+I** opens Settings. Choose Updates to adjust automatic checks and installation preferences.
- **Super+H** opens diagnostics. Scheduled checkups can make selected repairs and tell you when a problem requires attention.
- You can return to your existing desktop by signing out and choosing it on the login screen.

## Testing

Use the [test guide](docs/USER-GUIDE.md) with an authenticated preview supplied for your test. The graphical installer checks the release signature before requesting privileges.
Do not downgrade the desktop to the older stable code on Hyprland 0.57. Recovery requires a newer trusted release with the fix.

## Status and roadmap

Prime is in **public beta**. The goal for this stage is the first 10 people using it day to day.

- **Done in v2026.12.2:** the Settings app. Every page was built, tested and audited: Wi-Fi, Bluetooth, sound, displays, keyboard and shortcuts, power, accounts, backup to a drive, privacy and security, appearance and the rest.
- **Next:** the shell and daily use (Control Center, notifications, screen capture, window snapping and workspaces, search, quick pop-ups from the bar), Files and app store basics, first run, accessibility basics, and a visual polish pass.
- **Later:** cloud sync, an add-on marketplace, deeper accessibility, and schedules that follow sunset and sunrise.

Open items and the decisions behind them are in the [backlog](docs/audits/phase2-settings/BACKLOG.md).

## How Prime is built

Prime is built with AI coding agents, directed and released by a person. That is the process, and it is on record in this repository.

- **Direction.** Sean Morrissey sets what Prime should do, decides the acceptance criteria for each phase, and makes every ship or no-ship decision.
- **Implementation.** AI coding agents write the code and the tests, one item per commit, and report what was proven and what wasn't.
- **Independent audits.** At each phase gate, a different AI model from the one that wrote the code audits the code and the screens. Its findings are fixed or logged before release. The reports are kept in [docs/audits](docs/audits/), including the ones that failed a candidate.
- **Test-first fixes.** A finding is fixed together with a test that fails without the fix.
- **The release gate.** [`tools/run-gate.sh`](tools/run-gate.sh) runs 61 test suites, each in a throwaway home folder, plus a scan for personal information and a clean install in a container. Release candidates are also installed and upgraded in real-boot virtual machines and on two physical computers. The record for v2026.12.2 is the [Phase 2 gate report](docs/audits/phase2-settings/gate-2026-12-20.md).
- **Signed releases.** Sean signs each release tag with the Prime release key (since v2026.12.3-rc.7, the new key shown at the top of this page). Installed computers check that signature before they accept an update. Signing is done by Sean, never by an agent.

What this doesn't claim: the code is not hand-written, and an audit by a model is not a professional security review. If you find a problem, see [SECURITY.md](SECURITY.md) or open an issue.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md), the [changelog](CHANGELOG.md) and the [release requirements](docs/RELEASE.md). The maintainer's own desktop-to-repo workflow is in [docs/DESKTOP-SYNC.md](docs/DESKTOP-SYNC.md).

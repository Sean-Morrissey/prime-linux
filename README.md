# Prime Linux

Prime Linux is a customizable Hyprland desktop for CachyOS from New Age Organization LLC.
You keep your CachyOS kernel, packages, hardware support and original desktop.

**Public beta — v2026.12.2, signed public release (MIT).** Prime is verified on stock CachyOS in a VM and on physical hardware (login, Wi-Fi, audio, GPU, sleep/wake, lock/unlock, reboot, title bars), including an existing-machine upgrade and snapshot recovery. It is still a beta: back up first, and keep your original desktop available on the login screen.

## Modular preview

[Prime Core](docs/CORE.md) opens your desktop tools, translates application requests for several Linux package managers, and runs portable add-on actions. Start with Core alone, add the five-pack collection, or create a personal action with `prime-core create` and share it ([making add-ons](docs/ADDON-DEVELOPMENT.md)). The full desktop installer targets CachyOS and Arch.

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
2. git clone https://github.com/Sean-Morrissey/prime-linux.git, cd prime-linux, bash install.sh --yes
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
- **Signed releases.** Sean signs each release tag with the Prime release key. Installed computers check that signature before they accept an update. Signing is done by Sean, never by an agent.

What this doesn't claim: the code is not hand-written, and an audit by a model is not a professional security review. If you find a problem, see [SECURITY.md](SECURITY.md) or open an issue.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md), the [changelog](CHANGELOG.md) and the [release requirements](docs/RELEASE.md). The maintainer's own desktop-to-repo workflow is in [docs/DESKTOP-SYNC.md](docs/DESKTOP-SYNC.md).

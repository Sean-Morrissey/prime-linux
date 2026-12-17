# Prime Linux

Prime Linux is a customizable Hyprland desktop for CachyOS from New Age Organization LLC.
You keep your CachyOS kernel, packages, hardware support and original desktop.

**Public beta — v2026.12.1, signed public release (MIT).** Prime is verified on stock CachyOS in a VM and on physical hardware (login, Wi-Fi, audio, GPU, sleep/wake, lock/unlock, reboot, title bars), including an existing-machine upgrade and snapshot recovery. It is still a beta: back up first, and keep your original desktop available on the login screen.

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

For contributors, see the [desktop review workflow](docs/DESKTOP-SYNC.md), [changelog](CHANGELOG.md) and [release requirements](docs/RELEASE.md).

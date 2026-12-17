# Prime Linux

Prime Linux is a customizable Hyprland desktop for CachyOS from New Age Organization LLC.
You keep your CachyOS kernel, packages, hardware support and original desktop.

**Development preview.** The public stable version predates graphical setup.
Please wait for a verified installer and release announcement before installing on a daily-use machine.

## Everyday use

- **Super+Space** finds apps, settings and files. Offline suggestions use the local app and settings lists. Search works without an AI account.
- **Super+I** opens Settings. Choose Updates to adjust automatic checks and installation preferences.
- **Super+H** opens diagnostics. Scheduled checkups can make selected repairs and tell you when a problem requires attention.
- You can return to your existing desktop by signing out and choosing it on the login screen.

## Testing

Use the [test guide](docs/USER-GUIDE.md) with an authenticated preview supplied for your test. The graphical installer checks the release signature before requesting privileges.
Do not downgrade the desktop to the older stable code on Hyprland 0.57. Recovery requires a newer trusted release with the fix.

For contributors, see the [desktop review workflow](docs/DESKTOP-SYNC.md), [changelog](CHANGELOG.md) and [release requirements](docs/RELEASE.md).

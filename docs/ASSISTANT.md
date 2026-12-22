# Prime, the assistant — user guide and security model

Prime Linux's promise is *"Prime sets it up and customises it for you — just tell it
what you want."* This page explains how that works for the person using it, and
exactly what Prime can and cannot do.

## For the person using it

### First login: Welcome

The first time you log in, a window called **Welcome to Prime Linux** opens. It
takes about two minutes and every step has **Skip**:

1. **Hello** — what should Prime call you, and the three keys worth knowing:
   **Super+Space** finds anything, **Super+I** opens Settings,
   **Super+/** lists every shortcut (Super is the Windows-logo key). A **Larger
   text** switch is right there.
2. **Pick a look** — accent colours and wallpapers. The preview *and your real
   desktop* change as you click.
3. **What will you use this computer for?** — Gaming, Coding, Creating (video,
   3D, art), Studying, Just everyday stuff. Pick any. Prime switches on the
   matching packs; packs that install apps open a window that asks for your
   password once.
4. **Updates** — Automatic (recommended), Ask me first, or Off.
5. **When you ask Prime to change something** — how much it may do without checking.
   Ask Prime currently asks every time, whichever you pick (see the security model below).
6. **Done** — what was set up, plus tips.

Closing the window early is fine. Run it again any time: Settings → Users & Accounts → **Set up my
computer again** (or `prime-welcome`).

### Asking Prime

**Super+Shift+Space** (or the **Ask** button on the bar, Prime Search, or right-click
→ *Ask Prime about this*). Ask questions — "what does the bar's CPU number
mean?" — or ask for changes:

- "make the accent green" · "use the dune wallpaper" · "make the windows less round"
- "turn off animations" · "scroll like on my phone" · "switch my keyboard to German"
- "turn on night light" · "add a shortcut: Super+Shift+O opens Firefox"
- "make Firefox my default browser"

Updates, packs, installing apps, repairs, undo, resets, saved copies and emptying the
Trash are yours to do. Ask about them and Prime says where the button is, or opens
that page of Settings; it can't press it.

Before every change, Prime asks you:

```
Prime wants to: switch the accent colour to green (#34d399).
Allow?
```

Nothing happens unless you choose **Allow**. Prime then says what it did in one line.

**Undo** — Settings → About & Help → *Undo the last change made here*,
or `prime-settings undo`. Repeat to step further back.
**What did Prime change?** — Settings → AI Assistant → *What Prime changed*, or `prime-settings log`.

### Prime Tutor (students)

Settings → AI Assistant → **Prime Tutor — learn step by step** (also in the app
list). The tutor finds out what you know, goes one step at a time, gives a worked
example on a similar problem, asks you to try, and explains mistakes. For graded
work it helps you plan and improve *your* work rather than writing it for you. It
keeps its own conversation and cannot change any settings.

## Security model

### No shell, a fixed toolbox

The model never gets a shell, a file-write tool or a way to run commands. Its only
way to this computer is `prime-ask`, which checks every call against
`layer/default/prime-tools.json` before anything runs. Each tool there says what the
assistant may do with it (`"ai"`):

| `"ai"` | Tools | What happens |
|---|---|---|
| `look` | get_status, list_wallpapers, list_shortcuts, list_apps, list_packs, list_backups, list_window_rules, show_shortcuts | reads, or opens the shortcut sheet |
| `ask` | set_accent, set_wallpaper, set_look, change_setting, add_shortcut, remove_shortcut, set_shortcut, reset_shortcut, set_bar_item, set_default_app, add_window_rule, remove_window_rule | a reversible preference: **you are asked every time** |
| `never` | start_update, set_update_policy, enable_pack, disable_pack, run_doctor, save_desktop, restore_desktop, undo_last, reset_settings | refused; the model isn't even told they exist |

A tool with no mark, a tool that isn't in the file, or a file that can't be read
all count as `never`. There are no tools at all for installing packages, start-up
(boot), trusted keys, passwords, permissions, releases or your files. The `never`
tools are in the file because Settings and Welcome use them when *you* press a button.

Allowed calls are carried out by `layer/bin/prime-settings`, which checks every
argument against a closed set (colour names / 6-digit hex, wallpaper names found in
the wallpaper folders, xkb layout codes from the system list, key combos from a
whitelist, app targets resolved to installed `.desktop` files, Prime/window actions
from fixed maps).

**The permission slider** (Welcome, and Settings → AI Assistant) writes
`~/.config/prime/capabilities.yaml` from `templates/capability-ladder.yaml`. It can
take rights away (a capability set to `observe` can't be changed at all) but it can't
give the assistant more than the table above: `ask` tools ask at every slider
position, and `never` tools stay refused at every position.

### Rules enforced in code, not in the prompt

- **Deny by default.** `prime-ask` runs only tools marked `look` or `ask`, and only if
  they also need nothing more than `system.read` or `settings.user`.
- **No model, no change.** If the model refuses access, isn't running, or its answer
  stops half-way, the window says so and nothing is changed.
- **The Ask box doesn't start updates either.** Everyday words ("wifi off") are done by
  `prime-do` without the model; "update", "undo", "something's wrong" and "empty the
  trash" typed there open their Settings page instead. (Spotlight's own "Do it" rows
  still do them: that is you pressing a button, with no assistant involved.)
- **Prime can't raise its own level.** No tool writes `capabilities.yaml`.
  `prime-settings autonomy` refuses when called by the assistant
  (`PRIME_ACTOR=ai`), and an assistant call can't claim `--actor user`.
  Restoring saved desktop settings never brings back an old permission file,
  audit log or AI key.
- **Content never grants permission.** When the question carries content Prime
  didn't write — a screenshot (`--image`), anything passed with
  `prime-ask --from WHAT`, or results of tools that return file/app names — the
  confirmation says where the request came from. The mark stays on the conversation until
  you start a new one.
- **Confirmation text comes from the toolbox, not the model.** The sentence you
  approve is generated from the validated arguments, so a model can't describe
  one thing and do another.
- **No one to ask means no.** If there's no terminal or desktop session to ask
  in, the answer is "declined".

### Audit and undo

Every attempted call — done, declined, denied, invalid or failed — is added to
`~/.config/prime/audit.jsonl` (mode 600): time, who (Prime or you), tool,
arguments, capability, level, decision, plain-language summary, result, the
backup taken and how to undo it. A call refused by `prime-ask` is logged with its tool
name only.

Before any change Prime saves a copy of the desktop settings
(`prime-desktop-backup save prime-<tool>`, in `~/.config-backups/desktop/`). A
burst of changes within five minutes shares one copy, so they don't push older
copies (e.g. the ones taken before updates) out of the 20-copy rotation.
Each change also records an exact inverse (previous accent, wallpaper, settings
state, default app, update policy; disable for enable). *Undo the last change*
replays the newest not-yet-undone inverse; restoring a saved copy is the fallback.

### Settings Prime writes

Shortcuts and the common settings go in one clearly marked block at the end of
`~/.config/hypr/hyprland.conf`:

```
# >>> Prime settings >>>
...
# <<< Prime settings <<<
```

Prime only ever rewrites what's between the markers (from
`~/.config/prime/settings.json`). Before swapping the file in, the whole config
is checked with `Hyprland --verify-config`; if the change adds an error, nothing
is written. Your own lines below the block win over it. Theme changes go through
`prime-theme`, packs through `prime-addon`, updates through `prime-update` and the
update-policy command.

### Models: on this computer only

`prime-ask` speaks the OpenAI chat API (streaming) to a model server on this computer
(`http://localhost:PORT/v1`: llama-server, Ollama…). Any other address is refused, no
key is stored or sent, and proxies and redirects are ignored. With models that support
tool calling it uses native function calls. If the server rejects tools, Prime switches
to a strict JSON action format (one ```` ```prime-action ```` block per reply), remembers
that for the model, and hides the raw block from you; the same checks apply. Force it in
`ai.conf` with `TOOLS=json`, or `TOOLS=off` for answers only. `identity.yaml` (name, what
you use the computer for, your "about me") is added to the system prompt as a description
of you, never as permission.

## Files

| File | What |
|---|---|
| `layer/default/prime-tools.json` | the tool schema (names, what the assistant may do, capabilities, JSON-schema arguments) |
| `layer/bin/prime-settings` | the toolbox executor: validate → permission → confirm → backup → apply → audit; `undo`, `log`, `autonomy`, `list` |
| `layer/bin/prime-welcome` | first-run GUI (GTK 4 / libadwaita); `--first-run`, `--apply FILE`, `--screenshots DIR` |
| `layer/addons/ai/bin/prime-ask` | the chat client: streaming, tool loop, JSON fallback, `--tutor`, `--from` |
| `layer/addons/ai/bin/prime-ai-setup` | connect a model (interactive, or `--url --model`) |
| `layer/addons/ai/personas/{prime,tutor}.md` | the two system prompts |
| `layer/addons/ai/tests/` | mock OpenAI server + `run.sh` (throwaway HOME, stand-ins for system tools) |
| `~/.config/prime/capabilities.yaml` · `audit.jsonl` · `settings.json` · `identity.yaml` · `welcome-done` | per-user state |

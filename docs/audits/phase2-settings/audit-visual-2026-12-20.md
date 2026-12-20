# Prime Linux — Independent visual and UI audit

**Verdict — Settings has a good design foundation. The complete first-run experience falls short of the premium bar.**

The dark surfaces, restrained blue accent, rounded preference groups and graphical Appearance and Dock selectors are convincing. The biggest issues are inconsistent presentation between screens, unfinished states, excessive explanatory text and several places where the interface undermines confidence in what the computer is doing.

For the first ten ordinary users, I would address the MUST items before release.

I reviewed all 27 Settings pages through the contact sheets, inspected selected full-size captures and state-specific dialogs, and checked the corresponding source. This was a read-only visual and source audit. I did not run the application.

Source references below use `Settings` for `layer/bin/prime-system-settings` and `Welcome` for `layer/bin/prime-welcome`.

## MUST — Release blockers

### 1. Login screen — The first impression breaks the product identity

**Confirmed. Highest-impact visual issue.**

The stock SDDM greeter looks like an entirely different operating system. The white toolbar, rectangular avatar placeholder, exposed session selector, keyboard flag, oversized disconnected clock and generic background immediately undermine the desktop that follows.

**Fix**

- Use the Prime wallpaper with a subtle dark overlay.
- Centre a circular account avatar, display name and rounded password field.
- Put the clock and date above the account.
- Move keyboard layout, session selection and power controls into discreet corner menus.
- Replace the generic silhouette with a coloured initial matching the Settings account card.
- Remove “Select your user and enter password.”

The login screen should establish the same visual identity as Welcome, Settings and the lock screen.

### 2. Welcome and Apps — The computer contradicts itself about basic functionality

Welcome step 3 promises that web browsing, email, photos and music are already available. The clean-install Apps page subsequently reports that no browser or email application is installed.

An ordinary user discovering this after setup will wonder what else is missing.

**Fix**

Ensure the everyday applications are actually available, or offer their installation during setup. Make both screens use the same application detection logic.

Replace the two passive missing-app rows with actionable rows.

| Setting | Description | Action |
|---|---|---|
| Web browser | Choose an app to open websites | Find a browser |
| Email | Choose an app to open email links | Find an email app |

Remove the redundant “Just everyday stuff” checkbox if selecting it performs no action.

**Source** — Welcome line 50. Settings line 5554.

### 3. Welcome completion — The final impression looks unfinished

**Confirmed.** The summary shows `#60a5fa`, “About you / saved for alex” and “Prime may / Ask me first.” The second shortcut row is visibly sliced by the bottom action area.

The source also gives successful checkmarks to packs that are still installing or marked “coming soon.” The heading remains “You're all set” even when an operation fails.

**Fix**

Use a compact, single-screen summary with values aligned to the right.

| Setting | Value |
|---|---|
| Name | Alex |
| Accent colour | 🔵 Sapphire |
| Wallpaper | Tide |
| Assistant permissions | Ask me first |
| Updates | Automatic |

Resolve the default accent through the existing named palette. Use “Custom colour” for an unmatched value.

Replace the five-row shortcut section with a single **View keyboard shortcuts** link. Use **Get started** as the primary button.

Show distinct states for installed, installing, unavailable and failed operations. Change the heading to **“A few things need attention”** when necessary.

**Source** — Welcome lines 243–282, 360, 508–510 and 650–675.

### 4. Welcome step 5 — Encryption guidance is alarming and overly reassuring in different places

“Now is the cheapest time,” “there's nothing to lose” and instructions to start the installation USB again are inappropriate language in a polished onboarding flow. The user has just installed the computer and is now being encouraged to consider reinstalling it.

The screen also assumes there are no valuable files already present.

**Fix**

Reduce the page to one clear explanation.

> **Your drive isn't encrypted**
>
> Someone with physical access to this computer may be able to read your files. Drive encryption helps protect them if the computer is lost or stolen.
>
> You can continue with your current setup. Enabling encryption through the installer requires reinstalling the system. Back up your files first.

Provide **Learn about encryption** and **Continue**. Remove the duplicate Skip action from this informational step.

**Source** — Welcome lines 99–116 and 600–614. `prime-security` line 351.

### 5. Welcome — Window decorations and developer notifications appear mid-setup

Steps 1–3 have a clean, frameless appearance. Steps 4–6 suddenly acquire traffic-light window controls and a title bar. Two overlapping notifications appear, including `[hyprpm] Loaded plugins`.

This is one of the clearest hobbyist signals in the entire capture set. The desktop visibly finishes assembling itself in front of the user.

**Fix**

- Give Welcome an explicit, consistent decoration policy from its first frame.
- Keep successful background initialization silent during onboarding.
- Suppress technical plugin notifications from the user-facing session.
- Surface a single plain-English message only if an initialization failure requires action.

**Source** — `layer/bin/prime-titlebars` lines 73, 99, 109 and 117.

### 6. Welcome step 6 — Permission choices are unclear and appear before the assistant is configured

The permission slider looks like an ordinary volume control. “Handle the small stuff” and “Just do it” trivialize a consequential choice.

Meanwhile, the Settings AI Assistant page shows the assistant disabled and no local model configured. The user has little context for granting permissions.

Skipping this Welcome step also explicitly assigns the default permission, which can overwrite an existing choice when setup is repeated.

**Fix**

Move permissions into assistant setup. If retained in Welcome, use three selectable cards with explicit descriptions.

- **Always ask** — Review every change before Prime makes it.
- **Allow basic changes** — Let Prime adjust appearance and everyday preferences.
- **Allow additional changes** — Let Prime perform more requested actions automatically.

Explain the mandatory confirmations underneath. Preserve existing permissions when skipped.

**Source** — Welcome lines 56–59, 624–635 and 694–695. Settings line 5461.

### 7. Sound — Unavailable devices look functional

The clean-install page exposes “Dummy Output,” an active Test button, a volume slider and a microphone level of 100%, despite no genuine input device being listed.

“Microphone off” paired with an off switch and “Nobody can hear you until you switch it back” is particularly confusing. The static description contradicts the apparent state.

**Fix**

When no usable device exists, replace the controls with an informative empty state.

> **No audio output detected**  
> Connect speakers or headphones to play sound.

> **No microphone detected**  
> Connect a microphone to record audio.

Hide unavailable tests and meters. Rename the microphone switch **Mute microphone**, with a description that reflects its current state. Apply the same device detection to Camera & Microphone.

**Source** — Settings lines 3184–3220 and 4583.

### 8. Settings navigation — Too many pages lack visible orientation

At the captured window size, the sidebar ends around Top Bar. On later pages, including Privacy & Security, Apps and About, the selected destination is completely outside the visible sidebar.

The sidebar remains visually identical across numerous unrelated captures. A user arriving through search or a direct link loses their place.

**Fix**

- Automatically scroll the selected sidebar item into view whenever a page opens.
- Give the active row a restrained accent tint and accent-coloured icon.
- Keep search pinned.
- Show a subtle scroll indicator when additional categories exist below.
- Provide history navigation when following links between Settings pages.

The source selects the destination row, but the captures demonstrate that selection alone is insufficient.

**Source** — Settings lines 1696–1736 and 1882–1889.

---

## SHOULD — Significant polish and usability improvements

### 9. Settings throughout — Secondary typography is too faint and too dominant

Almost every row has a small grey explanatory sentence. At full size, many descriptions require deliberate reading. The repetition also makes straightforward pages feel more complicated than they are.

The appearance varies noticeably between the current clean-install theme and the earlier state-specific captures.

**Fix**

- Increase secondary text by approximately one rendered pixel at the captured scale.
- Raise secondary text contrast, targeting at least 4.5:1 for normal text.
- Reserve dimmer styling for genuinely disabled content.
- Remove descriptions that simply repeat a control's purpose.
- Give section headings slightly more distinction from ordinary row titles.

For example, **Mute** needs no “Silence everything” subtitle. **Volume** needs no explanation. Keep explanatory text for consequences, unusual behaviour and recovery.

**Source** — Settings shared styles around lines 1597–1615 and row helpers beginning at 1905.

### 10. Privacy & Security — The status banner oversimplifies the actual findings

The prominent green “This computer is protected” banner appears above a warning about remote sign-in, an unencrypted disk and network exceptions. The warning state captures also use awkward phrases such as “1 thing needs you.”

**Confirmed:** “10 rule(s)” is visible and looks like an untranslated implementation string.

**Fix**

Use precise status summaries that distinguish warnings from passed checks.

- **All checks passed**
- **1 recommendation to review**
- **1 issue needs attention**

Replace the network rule sentence with:

> 10 firewall rules allow connections from your home network.

Handle singular and plural properly. Put individual technical details behind a disclosure.

**Source** — Settings lines 5750–5765. `layer/bin/prime-security` lines 86 and 351.

### 11. Wi-Fi password dialog — Error state visibly clips the input

Both wrong-password captures show the lower portion of the password field cut off. The red error text begins immediately against the truncated field, and the dialog feels squeezed vertically.

This is a particularly important interaction because incorrect Wi-Fi passwords are common during setup.

**Fix**

Let the dialog grow to its natural content height. Keep the password field and its error message within the same layout container, with 8–12 pixels between them.

Use:

> Incorrect password. Check the spelling and try again.

Keep the complete focus outline, password visibility button and action buttons visible.

**Source** — Settings lines 2314–2351 and 2390.

### 12. Welcome step 1 — Too much introductory instruction

The first screen simultaneously asks for a name, teaches the Super key, presents three shortcuts, explains the Start menu and offers larger text.

“Three keys are all you need” is also inaccurate. The screen presents three combinations involving several different keys.

**Fix**

Lead with personalization.

> **Welcome to Prime Linux**  
> Let's make this computer yours. Setup takes about two minutes.

Keep the name field, larger-text control and Continue button. Replace the large shortcut group with one concise discovery hint.

> Press Super + Space to find apps, files and settings.

Put the remaining shortcuts behind **Explore keyboard shortcuts** or introduce them after setup.

**Source** — Welcome lines 451–470.

### 13. Welcome appearance picker — The current wallpaper is missing from the visible choices

The preview displays Tide, but the visible first row contains four different wallpapers. No selected wallpaper is visible without scrolling. Settings → Appearance handles this much better.

The oversized mock window also spends valuable space displaying the vague sentence “Your windows get this colour.”

**Fix**

Reuse the Settings appearance selector's order, labels, selection outlines and named colours. Put the current wallpaper first. Reduce preview height to approximately 160–180 pixels and show a realistic sample button, selected row and switch in the accent colour.

Both rows of bundled wallpapers should fit at the supplied screen height.

**Source** — Welcome lines 289–298 and 480–539.

### 14. Storage & Backup — The initial state emphasizes actions that cannot work

A new user sees a grey Choose button, a visually prominent but disabled blue Back up now button, a disabled Open button and a File History explanation containing `btrfs` and `CachyOS`.

An unavailable File History feature still offers **Get a file back**.

**Fix**

Make **Choose backup drive** the only primary action until a drive is configured. Reveal backup frequency, history and recovery actions once relevant.

For unsupported storage, use:

> **File History is unavailable on this drive**  
> You can still back up your files to an external drive.

Put filesystem requirements under **Learn more**. Hide restore actions when there are no recoverable versions.

**Source** — Settings lines 5404–5411. `layer/bin/prime-file-history` line 74.

### 15. Settings Home — Good foundation, weak hierarchy and duplicated navigation

Home displays “Settings,” “Prime,” “Home,” another large “Settings,” a search instruction, a search field and another search icon.

The account card is attractive, but the virtual-machine designation is irrelevant to changing an account. The desktop tiles also have inconsistent heights caused by wrapping descriptions.

**Fix**

- Keep one prominent Settings heading.
- Remove the redundant introductory search sentence.
- Show the separate search button only when the sidebar is collapsed.
- Remove machine information from the account card.
- Standardize tile height and limit descriptions to two balanced lines.
- Use a consistent subtle directional chevron for navigation cards.

**Source** — Settings lines 1682–1685, 1740–1741 and 6942 onward.

### 16. Navigation icons — The visual vocabulary is inconsistent

The clean-install sidebar mixes filled silhouettes, thin outlines and ambiguous symbols. Several icons, particularly Dock, Top Bar and Wi-Fi, are difficult to recognize at their rendered size.

The blue Home tiles are more coherent than the persistent navigation.

**Fix**

Use one bundled symbolic icon family with a consistent optical weight and 18-pixel rendering. Give ambiguous categories dedicated pictograms, particularly a screen with a bottom dock and a screen with a highlighted top bar.

Retain the neutral inactive icons and use accent colour for selection. The rest of the interface already has sufficient colour.

**Source** — Settings page definitions around lines 1390–1425 and sidebar construction around 1712–1714.

### 17. Bluetooth — Pairing failure offers no recovery

The refusal dialog says:

> Couldn't pair Example Phone: it refused to pair.

The only action is Close. The wording repeats the failure and leaves a novice stranded.

**Fix**

> **Couldn't connect to Example Phone**  
> Make sure the device is in pairing mode and accept the pairing request on its screen.

Provide **Try again** and **Cancel**. Tailor the explanation to timeouts, incorrect codes and rejected requests.

**Source** — Settings line 2697 and the pairing dialog around lines 2993–3080.

### 18. Wi-Fi & Network — Empty sections contradict the unavailable hardware state

The no-card state correctly explains that Wi-Fi is unavailable. Further down, Saved Wi-Fi networks tells the user to “Join a network above,” despite there being no network to join. Hotspot repeats the same limitation.

**Fix**

Lead with the active Ethernet connection. Show one concise Wi-Fi availability message. Hide empty saved-network and hotspot sections until a compatible adapter exists, while preserving access to existing saved profiles.

**Source** — Settings line 2575 and surrounding network page builder.

### 19. Graphics — The page reads like a diagnostic utility

**Confirmed:** “Hardware video decoding / default” looks unfinished.

Two identically named virtual graphics entries with identical driver descriptions compound the impression. The same repetition appears in About and Gaming.

The source determines the decoding label by inspecting a configured driver variable. That does not establish whether hardware decoding is active.

**Fix**

Use:

> **Video acceleration**  
> Automatic — apps choose when to use hardware acceleration.

For explicitly configured drivers, describe the configuration accurately and place the driver identifier under technical details.

Group identically named adapters with a count or distinguish them where meaningful. Do not discard genuinely separate devices.

**Source** — Settings lines 535–540, 592 onward and 5183–5202.

### 20. Processor, Graphics and Gaming — Too many thin destinations

Processor and Graphics dedicate entire pages to a handful of largely informational rows. Gaming has a pack switch and a link back to Graphics. Processor also repeats the Power mode control.

This increases navigation depth without giving the user much additional control.

**Fix**

Move Processor and Graphics under **About → Hardware details**, keeping their live information and search destinations. Keep Power mode in Power & Battery.

Gaming should become a substantive destination when gaming functionality is enabled. Before that, present it as a clearly explained optional pack under Apps.

**Source** — Settings page definitions around lines 1390–1425 and Graphics builder at 5183.

---

## NICE — Final refinement

### 21. Settings wording — Adopt one consistent editorial voice

Several phrases sound like developer commentary or conversational reassurance.

| Current wording | Suggested wording |
|---|---|
| Just everyday stuff | Everyday use |
| That's all ready already | Included with Prime |
| What's using it | CPU usage by app |
| A more technical tool | Advanced display settings |
| Whatever this says | Confirmation is always required for sensitive changes |
| Prime may | Assistant permissions |
| The way Prime ships | Recommended defaults |
| Nobody else yet | No other accounts |
| Look for printers | Find printers |

Choose a consistent regional spelling convention as well. The interface currently mixes “colour” and “Personalization.”

### 22. Welcome and Settings — Standardize the action language

Repeated generic buttons such as **Open**, **Show**, **Make**, **Look** and **Choose** require users to reread the entire row to understand the action.

Use descriptive verbs where the destination or consequence is unclear.

- **Find printers**
- **Create web app**
- **View history**
- **Manage shortcuts**
- **Choose drive**
- **Review updates**

Keep ordinary Open buttons for obvious external application launches.

**Source** — Settings shared action helper at line 1956 and individual page builders.

### 23. Reset controls — Reduce unnecessary destructive emphasis

The red Reset to defaults buttons appear repeatedly on otherwise calm preference pages. They attract disproportionate attention, particularly on short pages such as Dock.

Use a neutral **Restore defaults…** action at the bottom of the page. Reserve destructive colouring for the final confirmation when existing preferences will actually be replaced.

---

## What I would protect

These elements already meet or approach the intended standard.

- **Appearance** — The theme previews, wallpaper tiles and selected outlines are the strongest visual design in Settings.
- **Dock** — Graphical position and size choices communicate their effects immediately.
- **Display confirmation** — The timed Keep/Go back dialog is clear and reassuring.
- **Grouped preference rows** — The surface colours, corner radii and separators are generally well judged.
- **Account card** — The coloured initial supplies a useful human focal point.
- **Welcome footer** — The consistent action placement and visible progress are good foundations.

## Overall assessment

| Area | Current assessment |
|---|---:|
| Settings visual design | 7.5/10 |
| Settings navigation | 6.5/10 |
| Everyday usability | 6.5/10 |
| Empty and error states | 5.5/10 |
| Welcome experience | 6/10 |
| Login experience | 3/10 |
| Overall premium impression | **6/10** |

These are subjective design-review scores based on the supplied evidence, not measured usability-test results.

**My recommendation is to keep the existing Settings design language.** Invest the next iteration in the login screen, uninterrupted onboarding, truthful state reporting, typography and navigation. Those changes would produce a substantially more premium experience than adding more visual effects or additional settings pages.
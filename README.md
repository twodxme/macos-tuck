<p align="center"><img src="docs/icon.png" alt="Tuck's icon: a white glass chevron on a pink rounded square" width="128"></p>

# Tuck for macOS

<p>
  <a href="https://github.com/twodxme/macos-tuck/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/twodxme/macos-tuck?color=E0156B"></a>
  <a href="https://github.com/twodxme/macos-tuck/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/twodxme/macos-tuck/ci.yml?branch=main&label=tests"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/github/license/twodxme/macos-tuck?color=blue"></a>
  <img alt="macOS 13 or later" src="https://img.shields.io/badge/macOS-13%2B-555">
  <img alt="Network: only update checks you ask for" src="https://img.shields.io/badge/network-opt--in%20updates%20only-2EA44F">
</p>

Tuck the menu bar icons you rarely need behind a divider. Click the arrow, press a shortcut, or let it fold itself away again. Free, open source, and asleep almost all the time. [Website](https://twodxme.github.io/macos-tuck/) · sibling of [Tuck for Omarchy](https://github.com/twodxme/omarchy-tuck); both are at [twodxme.com/tuck](https://twodxme.com/tuck/).

**Tucked away:** one arrow, and a count of what's behind it.

![Tuck tucked away: an arrow with the number 5 sits left of the always-visible icons](docs/tucked.png)

**Open:** the tucked icons slide out left of the divider ( | ).

![Tuck open: five tucked icons appear left of a thin divider and the arrow](docs/open.png)

**⌥-click:** the always-hidden section, left of the dashed divider, shows too.

![Tuck showing everything: one more icon appears left of a dashed divider](docs/all.png)

macOS 13 or later, made for macOS 27. 0% CPU and no wakeups while tucked away, about 25 MB of memory, a 2.5 MB download. No network unless you ask for update checks, no data collected, no permissions unless you opt in.

## Install

```bash
brew tap twodxme/tap
brew trust twodxme/tap                 # newer Homebrew asks you to trust third-party taps
brew install --cask twodxme/tap/tuck   # the full name: Homebrew has another app called Tuck
```

Or download `Tuck.zip` from the [latest release](https://github.com/twodxme/macos-tuck/releases/latest) and move Tuck to /Applications. Or build it with only the Command Line Tools: `scripts/build-app.sh`, then copy `build/Tuck.app` to /Applications.

### Opening it the first time

Tuck isn't notarized (that needs a paid Apple Developer account), so macOS blocks each new download once, Homebrew and updates included:

1. Open Tuck. macOS says it can't check it; click **Done**.
2. In **System Settings → Privacy & Security**, click **Open Anyway** next to the message about Tuck.
3. Confirm with **Open Anyway**.

Control-click → Open no longer works since macOS 15. To skip the prompt, build Tuck yourself, or, for a copy you trust (say, one whose [attestation](#privacy-and-trust) you've checked), run `xattr -dr com.apple.quarantine /Applications/Tuck.app`.

### Uninstall

Quit Tuck from its menu and every icon comes back. Then `brew uninstall --zap --cask twodxme/tap/tuck`, or delete the app and run `defaults delete com.twodxme.tuck`. If you changed icon spacing, set it back to *macOS default* first.

## Use

1. Hold **⌘** and drag the icons you want out of the way to the **left of Tuck's divider** ( | ). Drag them right of the arrow to bring them back. The first time, a card shows where (**Settings → Hiding → Show Me** brings it back).
2. **Click** the arrow, or press **⌥⌘\\** anywhere. **Hold** the shortcut to peek; let go and they tuck away again.
3. **Right-click** the arrow for Tuck's menu.
4. Can't find the arrow? **Open Tuck again** from Finder or Spotlight and Settings comes up.

Tuck tucks away by itself after a few seconds or when you switch apps, but never under the pointer or while a menu is open.

### The menu

Right-click the arrow and the menu slides out of the bar: show or tuck away, everyday switches, tucked icons to open (the timer beside one shows it for a while), saved layouts, Clean Bar, Settings, Troubleshooting and Quit. It also says when something needs you: icons behind the notch, the divider on the wrong side of the arrow, an update, or why a « is back during a call.

<img src="docs/menu.png" alt="Tuck's menu: a dark panel with a Show Tucked Icons button with the shortcut and a Clean Bar button, an Options card with switches, and Settings, how-to, Troubleshooting and Quit buttons" width="392">

### Always-hidden section

**Settings → Hiding → Always-hidden section** adds a second, dashed divider. Icons left of it stay hidden even while Tuck is open. **⌥-click** the arrow to see them too.

### Clean Bar

On macOS 27, **Clean Bar** in the menu takes every app's icon off the bar, for presenting or sharing your screen. macOS's own items and Tuck's arrow stay. **Bring Icons Back** or opening Tuck ends it. It comes on by itself while you mirror your screen to a projector or TV. Needs *Take tucked icons off the menu bar* and Accessibility, and isn't offered while a camera or microphone is on (see [How it works](#how-it-works)).

### Tracking tucked icons

Turn on **Settings → Tucked Icons → Count and list tucked icons** (it asks for [Accessibility](#permissions)), and Tuck can:

- **count** tucked icons on the arrow, and **list** them in the menu and Settings, to open or untuck with a click
- **quick open**: a shortcut that lists tucked icons under the arrow; type a few letters, press Return, and its menu opens
- give an icon **its own shortcut** (⌃⌥1 to ⌃⌥9) or a **nickname** (click its name in Settings)
- **show new icons**: when an app adds an icon behind the divider, Tuck peeks and marks it *New*
- **spot icons behind the notch**, and tuck them away for you
- **show for a while**: bring an icon out for 10 minutes, then tuck it away again
- **suggest**: offer to untuck an icon you open five times in a week, or to tuck away ones you haven't clicked in a month. Say no and it stops asking. Counts stay on your Mac

Icons are recognized by app, name and place, with numbers left out, so iStat Menus' "CPU 13%" stays the same icon as the reading changes.

![Quick open: a menu under the arrow lists the tucked icons by name](docs/quick-open.png)

### Layouts

Save which icons are tucked as a **layout** (Work, Home) in Settings → Layouts, and apply it from Settings, the menu, or its own shortcut (⌃⌥⇧1 to ⌃⌥⇧9). Tuck ⌘-drags the icons across for you, borrowing the pointer for a moment.

**Change by itself**: rules apply a layout when a display is connected, an app is open, between two times, or on battery power. The first rule that matches wins; *When nothing matches* can name a layout to go back to. **Tidy up once a week** reapplies one so icons drift back.

### Switch layouts with a Focus

macOS doesn't tell apps which Focus is on, but Shortcuts can tell Tuck:

1. In **Shortcuts → Automation**, click **+**, pick **Focus**, choose **Work**, tick **When Turning On** and **Run Immediately**, then **New Blank Automation**.
2. Add **Open URLs** with `tuck://layout/Work`.
3. Repeat with **When Turning Off** and `tuck://layout/Home`.

Any Shortcuts automation works the same way. Write a space in a layout name as `%20`.

### Links

For scripts, Raycast or Shortcuts (Settings → About lists them, with copy buttons):

```bash
open tuck://toggle        # show or hide (also expand, collapse)
open tuck://all           # the always-hidden section too
open tuck://quickopen     # pick a tucked icon to open
open tuck://menu          # Tuck's menu (also settings)
open tuck://layout/Work   # apply the layout named Work
open tuck://clean         # Clean Bar on or off (macOS 27)
open tuck://reset-layout  # put the arrow and divider back in order
open tuck://guide         # the first-run guide
open tuck://diagnostics   # copy a diagnostics report
open tuck://help          # Troubleshooting
```

### Switching from another menu bar app

Coming from Hidden Bar, Ice or Dozer? Leave it running and open **Settings → General → Switching from**. Show its hidden icons, click **Find … Hidden Icons**, then **Quit … and Tuck Them**: Tuck takes over the same icons (and Hidden Bar's delay and always-hidden setting). Needs tracking. Bartender keeps a bar of its own, so it isn't covered.

### Backup

**Settings → General → Back Up Settings…** saves settings, shortcuts, layouts and rules to one file; **Load Settings…** restores them on any Mac. Open counts and click times stay behind.

## Settings

Seven sections, ⌘1 to ⌘7. Hiding sketches how the bar is split, so the divider explains itself.

<p>
  <img src="docs/settings.png" alt="Tuck's Settings, Hiding section: a sketch of the menu bar sections, then the tuck-away options and the always-hidden switch" width="49%">
  <img src="docs/settings-appearance.png" alt="Tuck's Settings, Appearance section: arrow styles as tiles, divider and tooltip switches, and icon spacing" width="49%">
</p>

**General**

| Setting | Default | |
|---|---|---|
| **Open on** | Click | *Hover* opens at the arrow and closes once the pointer leaves the bar. |
| **Shortcut** | ⌥⌘\\ | Or ⌃⌥⌘T, ⇧⌘\\, ⌃⌥\\, ⌥⌘/, ⌃⌥⌘O, none. Tap to toggle, hold to peek. |
| **Check for updates automatically** | off | Once a day. See [Updates](#updates). |
| **Show what's new after an update** | on | The new version's highlights in the menu, once. Read from the app; nothing is fetched. |
| **Install updates automatically** | off | Needs automatic checks, and Tuck somewhere it can update. |
| **Show tucked icons at launch** | off | |
| **Launch at login** | off | Tuck must be in /Applications. |
| **Settings file** | | Back up and load. See [Backup](#backup). |

**Hiding**

| Setting | Default | |
|---|---|---|
| **Tuck away automatically** | on, 10 s | 1–300 seconds. Waits while the pointer is in the bar or a menu is open. |
| **Wait a moment after you move away** | on | Two seconds more after the pointer leaves or a menu closes. |
| **Tuck away on app switch** | on | |
| **Open while ⌘-dragging menu bar icons** | off | So icons can be dropped into the tucked area. |
| **Always-hidden section** | off | |
| **Reset Arrow and Divider** | | Puts them back in order. |

**Displays** (filling the bar and the macOS 27 rows need Accessibility; the macOS 27 rows show once *Take tucked icons off the menu bar* is on)

| Setting | Default | |
|---|---|---|
| **Take tucked icons off the menu bar** | on | macOS 27: macOS hides tucked icons, so no « button appears. See [How it works](#how-it-works). |
| **Hide those icons too while tucked away** | off | Shown only when an app can't stay on the bar; hides it too while tucked away. |
| **Hide macOS's own icons left of the divider too** | on | Wi-Fi, clock and the like, if you ⌘-dragged them there. |
| **Show the front app's icons while tucked away** | off | The app you're using shows its tucked icons until you switch away. |
| **Clean Bar while mirroring your screen** | on | |
| **Explain the « during calls** | on | The menu says why the « is back while a camera or mic is on. |
| **Stay open on displays without a notch** | off | No tucking away by itself there; clicks and the shortcut still work. |
| **Fill the menu bar on displays without a notch** | on | Sizes the divider to the front app's menu, so no icons peek out beside it. |

**Tucked Icons** (all but the first need *Count and list tucked icons*)

| Setting | Default | |
|---|---|---|
| **Count and list tucked icons** | off | Needs Accessibility. **Repair Permission** appears if it's on but not working. |
| **Show count on the arrow** | on | |
| **Show new icons when apps add them** | on | |
| **Warn about icons hidden behind the notch** | on | |
| **Show tucked icons as a grid in Tuck's menu** | off | App icons instead of names; up to 28, name on hover. |
| **Suggest untucking icons I open often** | on | Off counts nothing. |
| **Suggest tucking icons I never click** | on | Off listens for nothing. |
| **Open and click counts** | | **Forget** clears them. |
| **Show for a while** | 10 min | 1–240 minutes. |
| **Quick open shortcut** | none | |
| **Nicknames** | none | Click a name under *Tucked now*; up to 40 characters, empty goes back. |
| **Icon shortcuts** | none | ⌃⌥1 to ⌃⌥9. |

**Layouts** (needs *Count and list tucked icons*)

| Setting | Default | |
|---|---|---|
| **Shortcut** (each saved layout) | none | ⌃⌥⇧1 to ⌃⌥⇧9. |
| **Show layouts in Tuck's menu** | on | |
| **Change by itself** | none | Rules: display, app, time of day, battery. Shown once you save a layout. |
| **Tidy up once a week** | off | Reapplies a layout every seven days when no rule matches. |
| **When nothing matches** | Leave as they are | Or a layout to go back to. |

**Appearance**

| Setting | Default | |
|---|---|---|
| **Arrow** | Chevron | Arrow, Triangle, Double, Dots, or any emoji or character. |
| **Fade the emoji while open** | on | |
| **Show divider while open** | on | |
| **Show tooltip on the arrow** | on | |
| **Icon spacing** | macOS default | *Compact* or *Tight* fit more icons beside the notch. Changes every app's spacing (they pick it up on relaunch). |

Settings live in `com.twodxme.tuck` defaults, so `defaults write com.twodxme.tuck autoHideSeconds -int 30` works and takes effect at once. Only changed settings are stored. Two expert keys have no UI:

```bash
defaults write com.twodxme.tuck collapsedLength -float 900              # divider width by hand, 100–5000
defaults write com.twodxme.tuck customHotKey -string "ctrl+opt+space"   # cmd/opt/ctrl/shift + a key
```

## Privacy and trust

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/privacy-dark.png">
  <img src="docs/privacy-light.png" alt="Privacy at a glance. Data Not Collected: Tuck doesn't collect, store, or send any data. No network by default: update checks only if you ask. No tracking: no analytics or crash reports. No permissions: Accessibility only if you opt in. Open source: MIT, zero dependencies." width="548">
</picture>

- **No network unless you ask.** No analytics, telemetry or crash reports. Update checks run only when you click **Check Now** or turn them on, at most daily, with nothing identifying beyond the version. Other web addresses are links you click. Check: `grep -rn "http" Sources/`.
- **Writes only its own settings**, to `com.twodxme.tuck`. With tracking on, that includes a week of open counts and when each shown icon was last clicked; turn the suggestions off and nothing is noted. *Compact* or *Tight* icon spacing also writes two macOS-wide keys, removed when you go back to *macOS default*.
- **Small enough to read**: about 8,500 lines of Swift, no third-party dependencies, MIT licensed.
- **Built in public.** Releases are built by [GitHub Actions](.github/workflows/release.yml) from the tagged commit, with a SHA-256 and a signed [build provenance attestation](https://docs.github.com/en/actions/security-for-github-actions/using-artifact-attestations):

  ```bash
  gh attestation verify Tuck.zip -R twodxme/macos-tuck
  shasum -a 256 -c Tuck.zip.sha256
  ```
- **Honest about signing.** Not notarized. Releases are signed with Tuck's own certificate and the hardened runtime, so the signature stays the same and macOS keeps Tuck's Accessibility permission across updates.

### Permissions

**None by default.** The shortcut and ⌘-drag detection need no permission.

**Accessibility**, when you turn on *Count and list tucked icons*: macOS has no other way to see or move other apps' menu bar icons. Once allowed, two default features use it too, without asking for it themselves: hiding tucked icons on macOS 27 (to see whose icons are shown) and filling the bar on displays without a notch (to measure the app menu).

### Resource use

![Activity Monitor filtered to Tuck: 0.0 % CPU, 0.59 seconds of CPU time, 4 threads, 0 idle wake ups](docs/activity-monitor.png)

Nothing polls. Listeners exist only while something needs them (app switches while open, clicks in the bar with tracking on, displays and apps for layout rules, the camera and microphone on macOS 27), and timers only for what you set up, with tolerance so macOS can batch them. Accessibility reads run in the background with a short timeout, so a frozen app can't stall Tuck. The fade as icons tuck away is drawn by macOS; Tuck's own part takes about 8 ms.

## Updates

In Settings → General: **Check Now**, or check daily and even install by yourself (both off by default). An update Tuck installs skips macOS's [first-launch check](#opening-it-the-first-time), so Tuck installs it only if:

1. it matches the SHA-256 published with the release,
2. it carries a valid **Ed25519 signature from Tuck's update key**, checked against the key built into Tuck (the private half lives only in the release workflow),
3. it unpacks to Tuck at the named version with its code signature intact, signed with the same certificate as your copy.

Anything missing stops the update. Homebrew installs update in place too, and `brew upgrade` still works.

## Languages

English, German, French, Spanish, Japanese and Simplified Chinese, following your Mac's language. Machine-assisted and checked against Apple's terms, not yet by native speakers: corrections welcome in `scripts/translations.py`.

## Troubleshooting

Start with **Settings → About → Check for Problems**: it finds the usual causes below and offers a fix. It also says if Tuck is using far more memory than its usual 25 MB, with a button to restart it. Tuck's menu (the lifebuoy) and `tuck://help` open this section.

### Nothing tucks away: the divider is right of the arrow

The divider ( | ) must be left of the arrow, or tucking away would push the arrow off too. Choose **Reset Arrow and Divider** in the menu or Settings → Hiding, or ⌘-drag the divider back. It happens when Tuck starts while another hider (or a second Tuck) is tucked away: open that one first, then start Tuck.

### Tucked icons show at the far left, or a « appears

- **macOS 27:** turn on **Settings → Displays → Take tucked icons off the menu bar** (needs Accessibility). During a call the « can come back until the camera and microphone are off: that's on purpose, so macOS's indicator stays.
- **A display without a notch:** turn on **Fill the menu bar on displays without a notch**.
- Still showing? Set the divider width by hand with `collapsedLength` (see [Settings](#settings)).

### One app's icons stay, or macOS hides icons it shouldn't

Some apps can't stay on the bar while macOS hides the rest (iStat Menus before 7.5.1). Tuck notices, uses its divider, and names the app in Settings → Displays. Update the app and press **Try Again**, or turn on **Hide those icons too while tucked away**.

### Other problems

- **Can't find the arrow:** open Tuck again from Finder or Spotlight; tuck some icons away, or try *Compact* icon spacing.
- **Accessibility is on but Tuck says it isn't:** **Settings → Tucked Icons → Repair Permission**.
- **A shortcut does nothing:** another app probably has it; pick a different one.
- **Tuck can't update itself:** Settings → General says why; usually it's running from Downloads, so move it to Applications.
- **Anything else:** **Settings → About → Copy Diagnostics** and paste it into [an issue](https://github.com/twodxme/macos-tuck/issues). It holds versions, display setup, changed settings and Tuck's recent log, with no icon or app names; you paste it yourself, so you can read it first.

## How it works

macOS gives apps no way to hide another app's icon. Tuck adds a divider and an arrow and, tucked away, stretches the divider so everything left of it is pushed off screen, like Hidden Bar and Ice. macOS drops items wider than about half the screen, so the divider is sized to just past the notch, or on a display without one, to the front app's menu (read through Accessibility).

On macOS 27, pushed icons land behind a « button instead. So Tuck holds macOS's visibility restriction (the one exam mode uses): macOS keeps only the named apps' icons on the bar and takes the rest off. Tuck names the apps right of its arrow, learned while open, and lets go when you open it, quit or crash, so icons can't be left hidden. Clean Bar names only Tuck; *Show for a while* and the front app's icons add one. It's an undocumented interface, so Tuck uses the divider where it's missing. While it's held, macOS:

- keeps or hides each app's icons together,
- keeps its own items (clock, Wi-Fi…) unless you ⌘-dragged them left of the divider, but hides Focus, Now Playing and the camera and microphone indicator. That's why Tuck lets go whenever a camera or microphone is on,
- can't keep apps it can't identify. Tuck checks every tuck-away against its arrow; if shown icons vanished, it switches to the divider within half a second and names the app.

## Develop

```bash
swift build
scripts/test.sh                 # swift-testing, Command Line Tools only; also draws the menu to .build/menu-snapshots/
scripts/strings.py              # after changing UI text: regenerate Resources/*.lproj (--check: what's missing)
scripts/build-app.sh --dev      # "Tuck Dev": own settings and items, tuck-dev:// links, runs next to Tuck
scripts/install-local.sh        # build, sign with ~/tuck-signing, install to /Applications
scripts/make-signing-cert.sh    # once: the release signing certificate
scripts/make-icon.sh            # redraw the app icon
scripts/make-trust-card.sh      # redraw the privacy card
/usr/bin/log stream --level info --predicate 'subsystem == "com.twodxme.tuck"'
```

To release, add notes under `## Unreleased` in CHANGELOG.md, then `scripts/release.sh X.Y.Z` (`--dry-run` to check). It tests, sets the version, tags and pushes; GitHub Actions builds, signs and publishes `Tuck.zip`; the script then bumps the [tap's cask](https://github.com/twodxme/homebrew-tap/blob/main/Casks/tuck.rb).

| Secret | What for |
|---|---|
| `SIGNING_CERT_P12`, `SIGNING_CERT_PASSWORD` | Tuck's self-signed certificate (`scripts/make-signing-cert.sh`; keep the .p12 offline), so Accessibility permission survives updates. Without it, builds are ad-hoc signed. |
| `UPDATE_SIGNING_KEY` | **Required.** The Ed25519 update key (`swift scripts/update-key.swift generate`; public half in `Updater.updatePublicKey`). Keep a copy offline: a new key means installed copies stop accepting updates. |
| `TAP_TOKEN` | Write access to `twodxme/homebrew-tap` only, for the cask pull request. Without it, the script opens it from your machine. |

Actions are pinned by commit SHA; Dependabot proposes updates monthly.

## License

MIT

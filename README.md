<p align="center"><img src="docs/icon.png" alt="Tuck's icon: a white glass chevron on a pink rounded square" width="128"></p>

# Tuck for macOS

<p>
  <a href="https://github.com/twodxme/macos-tuck/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/twodxme/macos-tuck?color=E0156B"></a>
  <a href="https://github.com/twodxme/macos-tuck/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/twodxme/macos-tuck/ci.yml?branch=main&label=tests"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/github/license/twodxme/macos-tuck?color=blue"></a>
  <img alt="macOS 13 or later" src="https://img.shields.io/badge/macOS-13%2B-555">
  <img alt="No third-party dependencies" src="https://img.shields.io/badge/dependencies-none-2EA44F">
  <img alt="Network: only update checks you ask for" src="https://img.shields.io/badge/network-opt--in%20updates%20only-2EA44F">
  <img alt="Signed build provenance" src="https://img.shields.io/badge/build-attested-2EA44F?logo=sigstore&logoColor=white">
</p>

Tuck the menu bar icons you rarely need behind a divider. Click the arrow, press a shortcut, or let it fold itself away again. [twodxme.github.io/macos-tuck](https://twodxme.github.io/macos-tuck/). The macOS sibling of [Tuck for Omarchy](https://github.com/twodxme/omarchy-tuck). Both are at [twodxme.com/tuck](https://twodxme.com/tuck/).

**Tucked away:** one arrow, and a count of what's behind it.

![Tuck tucked away: an arrow with the number 5 sits left of the always-visible icons](docs/tucked.png)

**Open:** the tucked icons slide out left of the divider ( | ).

![Tuck open: five tucked icons appear left of a thin divider and the arrow](docs/open.png)

**⌥-click:** icons in the always-hidden section, left of the dashed divider, show too.

![Tuck showing everything: one more icon appears left of a dashed divider](docs/all.png)

Tiny and asleep almost all the time: 0% CPU and no wakeups while tucked away, about 25 MB of memory (about 30 MB once you've used its menu), a 2.3 MB app. Never touches the network unless you ask it to check for updates, collects nothing, and needs no permissions unless you opt in. Works on macOS 13 and later, tested on macOS 27.

## Install

With [Homebrew](https://brew.sh):

```bash
brew tap twodxme/tap
brew trust twodxme/tap      # newer Homebrew asks you to trust third-party taps
brew install --cask twodxme/tap/tuck   # the full name: Homebrew has another app called Tuck
```

Or download `Tuck.zip` from the [latest release](https://github.com/twodxme/macos-tuck/releases/latest), unzip it, and move Tuck.app to /Applications.

Or build it yourself; only the Command Line Tools are needed, no Xcode:

```bash
scripts/build-app.sh        # -> build/Tuck.app, universal, ad-hoc signed
cp -R build/Tuck.app /Applications/
```

### Opening it the first time

Tuck isn't notarized (that needs a paid Apple Developer account), so macOS blocks it the first time it opens:

1. Open Tuck. macOS says it can't check it for malicious software; click **Done**.
2. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the message about Tuck.
3. Confirm with **Open Anyway** (and your password or Touch ID).

This is needed for every download, Homebrew included, and again after each update: every new version arrives as a new download that macOS hasn't seen. Since macOS 15 the old shortcut (Control-click the app and choose **Open**) no longer gets past this; System Settings is the only way.

Two ways around it, if you'd rather:

- **Build it yourself** (above). Nothing is downloaded, so macOS never asks.
- **Remove the download mark** macOS checks, after moving Tuck to /Applications. This switches off that check for Tuck only, so do it only for a copy you trust (one whose [attestation](#privacy-and-trust) you've verified, say):

  ```bash
  xattr -dr com.apple.quarantine /Applications/Tuck.app
  ```

A notarized build (signed with an Apple Developer ID) would open with no prompt at all, updates included; Tuck doesn't have one yet.

## Privacy and trust

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/privacy-dark.png">
  <img src="docs/privacy-light.png" alt="Privacy at a glance. Data Not Collected: Tuck doesn't collect, store, or send any data. No network by default: update checks only if you ask. No tracking: no analytics or crash reports. No permissions: Accessibility only if you opt in. Open source: MIT, zero dependencies." width="548">
</picture>

Tuck sits in your menu bar all day, so here is exactly what it does and doesn't do, and how to check each point yourself.

- **No network unless you ask.** Out of the box Tuck never connects to anything: no analytics, telemetry, crash reporting, or accounts. The one exception is updates, and only on request: clicking **Check Now** in Settings → General, or turning on *Check for updates automatically* (off by default), makes Tuck look up the latest release on GitHub's releases page (not its API, whose hourly limit shared networks run out of), at most once a day, with no cookies or identifiers beyond the version in its User-Agent. See [Updates](#updates). The other web addresses in the code are links you click, which open your browser: *GitHub* and *Report an Issue* in Settings → About, Troubleshooting (this README's section), and *See What's New* after an update. Check: `grep -rn "http" Sources/` (all in `Updater.swift`, `Help.swift`, `WhatsNew.swift` and the About pane).
- **No permissions by default.** Accessibility is asked for only when you turn on **Count and list tucked icons** or allow it in Settings → Displays (on macOS 27, to hide tucked icons with macOS), and only to see and move menu bar icons. See [Permissions](#permissions).
- **Writes only its own settings,** to `com.twodxme.tuck` in your user defaults. That includes, only with tracking on, which apps it has already checked for new icons, how often you open each tucked icon (a week's worth, for the untuck suggestion), and when each shown icon was last clicked (for the tuck suggestion); turn either off and nothing is noted. One exception, only if you choose *Compact* or *Tight* icon spacing: the two macOS-wide keys `NSStatusItemSpacing` and `NSStatusItemSelectionPadding`. Setting spacing back to *macOS default* removes them.
- **Small enough to read.** About 8,000 lines of Swift with no third-party dependencies, only Apple's frameworks. MIT licensed.
- **Releases are built in public, and you can prove it.** Each release is built by [GitHub Actions](.github/workflows/release.yml) from the tagged commit, after the tests pass. Since 1.2.2 every `Tuck.zip` carries a signed [build provenance attestation](https://docs.github.com/en/actions/security-for-github-actions/using-artifact-attestations) (Sigstore), so you can check that a download came from this repository's workflow and which commit it was built from, and a SHA-256 checksum. Homebrew checks the checksum for you; for a manual download:

  ```bash
  gh attestation verify Tuck.zip -R twodxme/macos-tuck   # built here, by CI, from this commit
  shasum -a 256 -c Tuck.zip.sha256                        # matches the published checksum
  ```

  Or skip the download and [build it yourself](#install).
- **Honest about signing.** Tuck isn't notarized, because notarizing needs a paid Apple Developer account. That is why macOS asks you to approve it after every download (see [Opening it the first time](#opening-it-the-first-time)). Since 1.4.0, releases are signed with Tuck's own self-signed certificate (your own builds are ad-hoc signed), always with the hardened runtime so nothing can be injected into Tuck. The certificate keeps the signature the same from release to release, so macOS keeps Tuck's Accessibility permission across updates. It doesn't satisfy Gatekeeper, so the approval step stays.

### Uninstall

Quit Tuck from its menu, then delete it. Tuck's divider goes with the app, so every icon comes back.

```bash
brew uninstall --zap --cask twodxme/tap/tuck   # Homebrew: app and settings
# or by hand:
rm -rf /Applications/Tuck.app
defaults delete com.twodxme.tuck
```

If you changed icon spacing, set it back to *macOS default* in Settings first, or remove it afterwards with `defaults -currentHost delete -g NSStatusItemSpacing; defaults -currentHost delete -g NSStatusItemSelectionPadding`.

## Use

1. Hold **⌘** and drag the menu bar icons you want out of the way to the **left of Tuck's divider** ( | ). Drag them right of the arrow to bring them back.
   The first time Tuck runs, a small card under the divider shows where, and Tuck stays open until you've got it. **Settings → Hiding → Show Me** brings it back.
2. **Click** the arrow to show or hide them, or press **⌥⌘\\** from anywhere.
3. **Hold** the shortcut to peek: the icons tuck away again when you let go.
4. **Right-click** (or ⌃-click) the arrow for Tuck's menu.
5. Can't find the arrow (behind the notch, say)? **Open Tuck again** from Finder, Spotlight or Raycast and Settings comes up.

### The menu

Right-click the arrow and Tuck's menu slides down out of the menu bar like a drawer: show or tuck away with one click, flip the everyday options, open a tucked icon (or, with the timer beside it, show it for a while), apply a saved layout, turn on the Clean Bar, or get to Settings, the how-to, Troubleshooting, and Quit. Escape, a click elsewhere, or another click on the arrow closes it.

<img src="docs/menu.png" alt="Tuck's menu: a dark panel with a Tuck card holding a Show Tucked Icons button with the shortcut and a Clean Bar button, an Options card with Tuck away automatically, Tuck away on app switch and Always-hidden section switches, and Settings, how-to, Troubleshooting and Quit buttons" width="392">

Tuck folds itself away after a few seconds, or as soon as you switch to another app, but never under the pointer or while a menu is open. Arrow keys move through the menu, Escape or ⌘-Tab closes it.

If the arrow and divider ever end up the wrong way round (divider right of the arrow, so nothing can tuck), the menu says so and offers **Reset Arrow and Divider**, which puts them back in order without touching your other icons. It's also in Settings → Hiding. If Tuck starts while another menu bar hider (or a second copy of Tuck) is tucked away, macOS puts Tuck's new icons behind it; Tuck waits for them to come on screen before checking the layout and tucking away.

### Always-hidden section

Turn on **Settings → Hiding → Always-hidden section** (or the switch in Tuck's menu) and a second, dashed divider appears. Icons left of it stay hidden even while Tuck is open: the place for icons you need once a month. **⌥-click** the arrow (or `open tuck://all`) to show them too.

### Clean bar

On macOS 27, **Clean Bar** in Tuck's menu (or `open tuck://clean`) tucks away and takes every app's icon off the menu bar, not just the tucked ones: for presenting, recording or sharing your screen. macOS's own items (clock, Wi-Fi, battery, Control Center…) stay, and so does Tuck's arrow. **Bring Icons Back**, or opening Tuck, ends it. With *Clean Bar while mirroring your screen* on (the default), it comes on by itself when you mirror your screen to a projector or TV, and goes off again when mirroring stops, unless you ended it yourself. It uses macOS's restriction (see [How it works](#how-it-works)), so it needs *Take tucked icons off the menu bar* and Accessibility, and isn't offered while a camera or microphone is on: the restriction would take macOS's indicator for them off the bar too. Without it, Clean Bar isn't in the menu and `tuck://clean` just tucks away.

### Tracking tucked icons

Turn on **Settings → Tucked Icons → Count and list tucked icons** (it asks for Accessibility; see [Permissions](#permissions)) and Tuck can:

- show **how many icons are tucked**, next to the arrow
- list them in Settings with an **Untuck** button each, which moves the icon right of the arrow for you
- list them in the menu too, with app icons: click one to open it
- **quick open**: a shortcut (set in Settings → Tucked Icons once tracking is on) that lists tucked icons under the arrow. Type a few letters, press Return, and that icon's menu opens. Dismiss it and Tuck tucks away again.
- **a shortcut per icon**: give a tucked icon ⌃⌥1 to ⌃⌥9 in Settings → Tucked Icons, and that shortcut opens its menu straight away
- **nicknames**: click a tucked icon's name in Settings → Tucked Icons and type a better one ("Backup" for an app's "Item-0"); Tuck's menu, Quick Open and tips use it from then on. Clear it to go back. Nicknames stay on this Mac, and Copy Diagnostics only counts them
- **icons with live readings**: Tuck knows each icon by its app, its name and its place among that app's icons. Numbers in the name are left out, so an icon showing a reading (iStat Menus' "CPU 13%") keeps its layouts, shortcut, nickname and counts as the reading changes
- **show new icons**: macOS puts a newly launched menu bar app's icon at the far left, which is behind Tuck's divider. When a menu bar app Tuck hasn't seen before launches, Tuck peeks: if the app added an icon, Tuck stays open with it marked *New*; if not, it tucks away again and won't check that app again
- **spot icons behind the notch**: the menu names the icons hidden under the camera housing, where macOS draws nothing, with **Tuck Away** to move them left of the divider
- **layouts**: save which icons are tucked under a name (Work, Home) in Settings → Layouts, and apply one later, from Settings, from a button in Tuck's menu, or with a shortcut of its own (⌃⌥⇧1 to ⌃⌥⇧9); Tuck moves the icons across the divider for you
- **change by itself**: rules in Settings → Layouts apply one when a display other than the Mac's own is connected, when an app is open, between two times of day, or while the Mac runs on its battery; the first rule that matches wins, and *When nothing matches* can name a layout to go back to. Tuck checks when displays change, apps open or quit, a rule's time comes round, the Mac is plugged in or unplugged, or it wakes, and waits while a mouse button is down, since moving icons borrows the pointer for a moment. macOS doesn't tell apps which Focus is on, so for a Focus make a Shortcuts automation that opens `tuck://layout/Work` (see [Switch layouts with a Focus](#switch-layouts-with-a-focus))
- **suggest untucking**: if you open the same tucked icon five times in a week, the menu offers to move it back into view (or not to ask again). The counts stay on your Mac
- **show for a while**: the timer button beside a tucked icon in Tuck's menu brings it out for 10 minutes (Settings → Tucked Icons sets how long), to watch a download, say, then tucks it away again. On macOS 27 that app's icons are simply shown on top while Tuck is tucked away, with nothing moved; otherwise Tuck moves the icon out and back
- **suggest tucking**: Tuck notes which menu bar icon each click lands on, and when shown icons haven't been clicked in a month (and Tuck has known them that long), the menu names them with **Tuck Away**, or ✕ not to ask about them again. macOS's own icons are left out. Only when each icon was last clicked is kept, on your Mac

![Quick open: a menu under the arrow lists the tucked icons by name](docs/quick-open.png)

### Links

For scripts, Raycast, Shortcuts, or a keyboard tool:

```bash
open tuck://toggle      # show or hide
open tuck://expand      # show
open tuck://collapse    # hide
open tuck://all         # show the always-hidden section too, or back
open tuck://quickopen   # the quick open menu
open tuck://menu        # Tuck's menu
open tuck://settings
open tuck://diagnostics # copy a diagnostics report, as Settings → About → Copy Diagnostics does
open tuck://layout/Work # apply the saved layout named Work
open tuck://reset-layout # put the arrow and divider back in order
open tuck://guide       # show the first-run guide again
open tuck://help        # open Troubleshooting, below, in your browser
open tuck://clean       # Clean Bar: every app's icon off the bar, or back (macOS 27)
```

In the Shortcuts app, use the **Open URLs** action with any of these: that's how a Focus or a location can drive Tuck. Displays, apps and times of day are built in: see *change by itself* under [Tracking tucked icons](#tracking-tucked-icons).

### Switch layouts with a Focus

macOS doesn't tell apps which Focus is on, but the Shortcuts app can tell Tuck. Say you have layouts named Work and Home:

1. Open **Shortcuts**, choose **Automation** in the sidebar, and click **+** (New Automation).
2. Pick **Focus**, choose **Work**, tick **When Turning On**, and choose **Run Immediately**. Click **Next**, then **New Blank Automation**.
3. Add the **Open URLs** action and type `tuck://layout/Work`. Click **Done**.
4. Do the same with **When Turning Off** and `tuck://layout/Home`, so your icons go back when the Focus ends.

The same works for any automation Shortcuts offers, like arriving somewhere or joining a Wi-Fi network. Layout names with spaces need `%20` in place of each space (`tuck://layout/Deep%20Work`).

### Switching from another menu bar app

Coming from Hidden Bar, Ice or Dozer? With that app still running, open Tuck's Settings → General: a *Switching from* section appears. Have the other app show its hidden icons, click **Find Hidden Bar's Hidden Icons** (or Ice's, or Dozer's), and Tuck lists the icons left of that app's divider (none of these apps keeps a list of its own, only where its divider is). **Quit … and Tuck Them** quits the other app and tucks the same icons away. From Hidden Bar, Tuck also takes its tuck-away delay and whether the always-hidden section is on. Needs *Count and list tucked icons* and Accessibility, to see and move the icons. Remove the other app from your login items afterwards. Bartender keeps its icons in a bar of its own rather than behind a divider, so it isn't covered.

### Backup

**Settings → General → Back Up Settings…** saves your settings, shortcuts, layouts and rules to one file; **Load Settings…** puts them back, on this Mac or another. Open counts and click times aren't in it: they belong to the Mac they were counted on. Layouts name icons by their app, so on a Mac without that app those icons are left alone.

## Updates

Settings → General → **Updates**. Nothing here runs unless you use it.

- **Check Now** asks GitHub for the latest release and says whether there's a newer Tuck. If there is, Tuck's menu shows it too.
- **Check for updates automatically** (off by default) checks once a day. macOS schedules the check around its own work, so it costs no wakeups of Tuck's own.
- **Install updates automatically** (off by default) installs a newer version as soon as a check finds it, then restarts Tuck.

Installing in place is careful about what it runs, because an update Tuck installs itself skips macOS's [first-launch check](#opening-it-the-first-time). Tuck downloads `Tuck.zip` and installs it only if all of these hold, replacing nothing otherwise:

1. It matches the SHA-256 published with the release.
2. It carries a valid **Ed25519 signature made with Tuck's update key**, checked against the public key built into Tuck (the scheme Sparkle uses). The private key lives only in the release workflow's secrets, so a file swapped on GitHub, or anywhere between, fails here.
3. It unpacks to Tuck, at the version the release names, with its code signature intact.
4. If your copy is signed with Tuck's release certificate, the download is signed with the same one.

A missing or unreadable signature stops the update: Tuck never falls back to the certificate alone.

Updating in place starts with 1.4.0: copies from before have no updater, so install 1.4.0 by hand (or with Homebrew). From then on Tuck can update itself.

Installed with Homebrew? Tuck updates itself in place there too. `brew upgrade` still works as well; if Tuck already updated itself, it just installs the same version again.

## Languages

Tuck speaks English, German, French, Spanish, Japanese and Simplified Chinese, following your Mac's language (System Settings → General → Language & Region, where you can also set it for Tuck alone). The translations are machine-assisted and were reviewed against Apple's own terms, but not yet by native speakers; corrections are welcome in `scripts/translations.py`.

## Settings

Settings has seven sections in a sidebar: General, Hiding, Displays, Tucked Icons, Layouts, Appearance, and About. Hiding sketches how the menu bar is split up, so the divider trick explains itself; Displays holds taking tucked icons off the menu bar (macOS 27) and what only matters on a display without a notch. ⌘1 to ⌘7 switch sections. Layouts holds saved layouts and the rules that switch between them. About lists every `tuck://` link, each with a button that copies its command.

<p>
  <img src="docs/settings.png" alt="Tuck's Settings, Hiding section: a sketch of the menu bar sections, then the tuck-away options and the always-hidden switch" width="49%">
  <img src="docs/settings-appearance.png" alt="Tuck's Settings, Appearance section: arrow styles as tiles, divider and tooltip switches, and icon spacing" width="49%">
</p>

Each section's settings, in the order Settings shows them:

**General**

| Setting | Default | |
|---|---|---|
| **Open on** | Click | *Hover* opens when the pointer reaches the arrow and closes once it leaves the menu bar. |
| **Shortcut** | ⌥⌘\\ | Also ⌃⌥⌘T, ⇧⌘\\, ⌃⌥\\, ⌥⌘/, ⌃⌥⌘O, or none. Tap to toggle, hold to peek. |
| **Check for updates automatically** | off | Once a day, from GitHub. See [Updates](#updates). |
| **Show what's new after an update** | on | After Tuck is updated (by itself, Homebrew or by hand), its menu shows the new version's highlights once, from the release notes inside the app. **See What's New** opens the full notes in your browser; ✕ dismisses it. Nothing is fetched. |
| **Install updates automatically** | off | Needs automatic checks, and Tuck in a folder it can update (not run straight from the download). Only updates signed with Tuck's update key install. |
| **Show tucked icons at launch** | off | |
| **Launch at login** | off | Tuck must be in /Applications. |
| **Settings file** | | *Back Up Settings…* and *Load Settings…*. See [Backup](#backup). |

**Hiding**

| Setting | Default | |
|---|---|---|
| **Tuck away automatically** | on, 10 s | 1–300 seconds. Waits while the pointer is in the menu bar or a menu is open. |
| **Wait a moment after you move away** | on | Once the pointer has left the menu bar or a menu has closed, auto-hide waits two seconds more before tucking away, so icons don't vanish the instant you leave. |
| **Tuck away on app switch** | on | |
| **Open while ⌘-dragging menu bar icons** | off | Opens as you start rearranging, so icons can be dropped into the tucked area. |
| **Always-hidden section** | off | |
| **Reset Arrow and Divider** | | Under *Arrow and divider* (also `tuck://reset-layout`). Puts the arrow and divider back in order. |

**Displays**

| Setting | Default | |
|---|---|---|
| **Take tucked icons off the menu bar** | on | macOS 27, every display. Instead of pushing tucked icons past the divider (which makes macOS show its own « button for them, at the far left on a display without a notch), Tuck asks macOS to keep only the shown apps' icons on the bar. See [How it works](#how-it-works) for what macOS hides along with them. Needs Accessibility, to see which icons are shown; without it, or on an older macOS, Tuck uses the divider. |
| **Hide those icons too while tucked away** | off | macOS 27, shown only when an app can't stay on the bar under macOS's restriction (see [How it works](#how-it-works)). Tucked away, macOS hides that app's icons too, so no « appears; open, they show. |
| **Hide macOS's own icons left of the divider too** | on | macOS 27, with tucked icons taken off the bar. macOS keeps its own items (clock, Wi-Fi, battery…) on the bar unless told otherwise; Tuck tells it to let go of the ones you ⌘-dragged left of the divider, recognized by the name their menu bar item carries. One it doesn't recognize stays. |
| **Show the front app's icons while tucked away** | off | macOS 27, with tucked icons taken off the bar. The app you're using shows its own tucked icons (in place, left of the divider), and they go again when you switch away. Nothing is moved. |
| **Clean Bar while mirroring your screen** | on | macOS 27, with tucked icons taken off the bar. Mirroring your screen (to a projector, TV or AirPlay) turns on the Clean Bar; stopping turns it off again, if Tuck turned it on. Not while a camera or microphone is on. |
| **Explain the « during calls** | on | macOS 27. While a camera or microphone is on, Tuck lets go of macOS's restriction so the camera and microphone indicator stays on the bar, and the « can come back. With this on, Tuck's menu says why while tucked away. |
| **Stay open on displays without a notch** | off | Tuck doesn't tuck away by itself (at launch, on a timer, on app switch) while the menu bar is on a display with room to spare. Clicks and the shortcut still work. |
| **Fill the menu bar on displays without a notch** | on | On a display without a notch, tucked icons could stay in view at the far left: beside a short app menu the divider can't reach (macOS won't let one item span more than half the screen), and beside a long one macOS drops the divider. While tucked away there, Tuck sizes the divider to the front app's menu and widens its arrow leftwards with blank space for the rest (clicks on the blank part do nothing). Needs Accessibility, to measure the app menu. |

**Tucked Icons** (everything below *Count and list tucked icons* needs it)

| Setting | Default | |
|---|---|---|
| **Count and list tucked icons** | off | Needs Accessibility. **Repair Permission** shows under it when Accessibility is on in System Settings but not working. |
| **Show count on the arrow** | on | |
| **Show new icons when apps add them** | on | |
| **Warn about icons hidden behind the notch** | on | The menu names them, with **Tuck Away**. |
| **Suggest untucking icons I open often** | on | Off counts nothing. |
| **Suggest tucking icons I never click** | on | Listens for clicks in the menu bar to note which icon each lands on. Off listens for nothing. |
| **Open and click counts** | | **Forget** clears both suggestions' counts, and the suggestions you turned down. |
| **Show for a while** | 10 min | 1–240 minutes. How long the timer button in Tuck's menu brings a tucked icon out. |
| **Quick open shortcut** | none | Same choices as the main shortcut; ignored if they clash. |
| **Nicknames** | none | Click an icon's name under *Tucked now* to rename it, up to 40 characters. Shown in Tuck's menu, Quick Open, tips and Settings. Empty goes back to the icon's own name. |
| **Per-icon shortcuts** | none | ⌃⌥1 to ⌃⌥9, one icon each, picked beside it under *Tucked now*. All assigned ones are listed under *Icon shortcuts*, tucked right now or not. |

**Layouts** (needs *Count and list tucked icons*)

| Setting | Default | |
|---|---|---|
| **Layout shortcuts** | none | ⌃⌥⇧1 to ⌃⌥⇧9, one layout each, picked beside it under *Saved layouts*. Pressing one applies that layout. |
| **Show layouts in Tuck's menu** | on | Saved layouts as one-click buttons in Tuck's menu. |
| **Change by itself** | none | Rules: a display connected, an app open, between two times, or on battery power, each applying a layout. The first that matches wins. |
| **Tidy up once a week** | off | Applies the chosen layout again every seven days, when no rule matches, so icons dragged across since go back. The first tidy comes a week after you turn it on. |
| **When nothing matches** | Leave as they are | Or a layout to go back to when no rule matches. |

**Appearance**

| Setting | Default | |
|---|---|---|
| **Arrow** | Chevron | Arrow, Triangle, Double chevron, Dots, or Emoji: any emoji (or character) you type or choose, shown in place of the arrow whether open or tucked away. Emoji keep their colors; a letter or symbol follows the menu bar's light or dark look. A preview above the choices shows the arrow tucked away and open. |
| **Fade the emoji while open** | on | With an emoji arrow: drawn faded while Tuck is open, since an emoji doesn't turn around like the arrow. |
| **Show divider while open** | on | |
| **Show tooltip on the arrow** | on | |
| **Icon spacing** | macOS default | *Compact* or *Tight* fit more icons beside the notch. Changes every app's spacing; apps pick it up when they relaunch, all of them after you log out. |

Settings live in `com.twodxme.tuck` defaults, so `defaults write com.twodxme.tuck autoHideSeconds -int 30` works too, and takes effect at once. Values Tuck doesn't understand fall back to the default. Only settings you've changed are stored, so if a later version improves a default you get it.

Two expert keys have no UI. If icons stay visible on some display, set the collapsed divider width by hand (100–5000 points; delete the key to go back to automatic):

```bash
defaults write com.twodxme.tuck collapsedLength -float 900
```

And for a shortcut beyond the presets, name modifiers (`cmd`, `opt`, `ctrl`, `shift`; at least one of the first three) and a key (a letter, digit, punctuation, `space`, `return`, `tab`, `escape`, `delete`, arrows, `f1`–`f12`):

```bash
defaults write com.twodxme.tuck customHotKey -string "ctrl+opt+space"
```

Settings → General shows when a custom shortcut is in use, with **Use a Preset** to go back.

If macOS itself uses a shortcut (Spotlight, screenshots, Mission Control), Settings says so instead of leaving it silently dead. Other apps' shortcuts can't be seen by any app, so if one does nothing, another app probably has it: pick a different one.

## Permissions

**None by default.** The shortcut uses Carbon hot keys and ⌘-drag detection uses a mouse-press monitor; neither needs a permission.

**Accessibility**, if you turn on *Count and list tucked icons*: macOS has no other way to see other apps' menu bar icons or move them. Two features that are on by default use it too once it's allowed, and never ask for it themselves: the menu bar fill (to measure the front app's menu) and, on macOS 27, taking tucked icons off the menu bar (to see whose icons are shown). Settings says when one of them is waiting for it.

Since 1.4.0, releases are signed with Tuck's own certificate, so macOS keeps the permission across updates. Coming from 1.3.0 or earlier (ad-hoc signed, so macOS sees each version as a different app), or running your own build, the old entry can stay switched on but do nothing. Settings → Tucked Icons then shows **Repair Permission**, which removes Tuck's stale entry and asks again (the same as `tccutil reset Accessibility com.twodxme.tuck`).

## Resource use

Tuck is built to disappear. Here it is in Activity Monitor a few minutes after launch, with its menu opened and closed in between: no CPU, no idle wake-ups, and just over half a second of CPU time in total.

![Activity Monitor filtered to Tuck: 0.0 % CPU, 0.59 seconds of CPU time, 4 threads, 0 idle wake ups](docs/activity-monitor.png)

- **Update checks are opt-in and scheduled by macOS**, once a day, only if you turn them on.
- **Nothing polls.** Timers run while Tuck is open (auto-hide, hover), plus single timers for what you set up yourself: a layout rule's next time, the weekly tidy-up, an icon shown for a while. All carry tolerance, so macOS can batch them with its own wakeups.
- **Listeners are event-driven and scoped.** The app-switch observer exists only while open, or while tucked on a display without a notch (to size the divider to the front app's menu, which also follows the front app's windows); the ⌘-drag monitor and the app-launch observer (for new icons) only while tucked, and only if you turned them on. With tracking on, a mouse-press monitor notes which menu bar icon a click lands on (for *Suggest tucking*), asking Accessibility only for clicks in the menu bar; layout rules, if you have any, listen for displays changing, apps opening and quitting, the power source changing, and waking, plus one timer to the next rule's time (or the next weekly tidy-up). With *Show the front app's icons* on, an app-switch observer runs while tucked away; *Show for a while* sets one timer for when the icon goes again. On macOS 27, with tucked icons taken off the bar: CoreAudio and CoreMediaIO tell Tuck when a microphone or camera turns on or off, and while Tuck holds macOS's restriction it watches for MenuBarAgent restarting.
- **Accessibility scans run only while open**, plus a quick read of the menu bar on displays without a notch when the bar changes, and on macOS 27 one read half a second after Tuck opens or tucks away (whose icons are shown). All of it runs in the background, asking apps in parallel with a short timeout so a frozen app can't stall them (~0.3 s).
- **Small build**: optimized for size and stripped; the universal binary is about 1 MB, the whole app (icon included) about 2.3 MB.

The short fade as icons tuck and untuck is drawn by macOS, not Tuck. Tuck's own work takes about 8 ms; the rest (roughly a fifth of a second before macOS redraws, then its fade) happens in the system menu bar process and can't be shortened by an app.

## How it works

macOS gives apps no way to hide another app's menu bar icon. Tuck adds a divider and an arrow, and while tucked stretches the divider so everything left of it is pushed off screen: the approach of Hidden Bar, Dozer, and Ice. The always-hidden section is a second divider that stays stretched while Tuck is open.

Recent macOS drops a menu bar item wider than about half the screen, so the divider is sized to just past the space right of the notch (or just under half the screen without one) instead of a fixed huge width, and resized when displays change. On a display without a notch the right length depends on the front app's menu: too short leaves room beside it for icons, too long and macOS drops the divider. So there Tuck sizes the divider to that menu, read through Accessibility (every running app's, so a switch is answered at once, then checked), and the arrow, right against the divider, takes any rest as blank space of its own. The always-hidden divider, stretched while Tuck is open, is sized the same way. Tuck also measures again when icons right of the arrow come or go, and when a window opens or comes forward in the front app, since a menu can change length without an app switch. Tuck refuses to collapse if the divider ends up right of its arrow (that would push the arrow away too) and says so in the arrow's tooltip.

On macOS 27 Tuck doesn't push tucked icons anywhere. Pushed past the divider, they no longer fit, and macOS 27 puts icons that don't fit behind a « button of its own at the left end of the icons: right after the app menu on a display without a notch, however the divider is sized. Instead, Tuck holds the visibility restriction macOS uses for exam mode: macOS keeps only the named apps' icons on the bar and takes the rest off, with nothing left over to overflow. Tuck names the apps with an icon right of the arrow, learned by reading the bar while it's open, and lets go when you open it. The Clean Bar names none but Tuck; *Show the front app's icons* and *Show for a while* add an app to the list while tucked away, which is why they move nothing. macOS ends the restriction the moment Tuck lets go, quits or crashes, so icons can't be left hidden. It's an undocumented interface (the same one other menu bar managers use on macOS 27), so Tuck looks it up as it runs and uses the divider on a macOS without it. What macOS does while a restriction is held:

- It keeps or hides an app's icons together. An app with icons on both sides of the divider stays.
- Of its own items it keeps the clock, Control Center, battery, Wi-Fi, Bluetooth, sound, displays, keyboard and screen mirroring, except those you ⌘-dragged left of the divider (with *Hide macOS's own icons left of the divider too*). Focus, Now Playing and Live Activities leave the bar while Tuck is tucked away. So does the camera and microphone indicator, so Tuck lets go of the restriction (and uses the divider) whenever a camera or microphone is on.
- It can't keep the icons of an app it can't identify, such as iStat Menus before 7.5.1 (started by a launch agent). Tuck checks every tuck-away against its own arrow, which stays put when the same icons are right of it: if it moves, shown icons were hidden, and Tuck switches to the divider within half a second. It names the app in Settings and doesn't try again until that app updates, or you press Try Again. Or turn on **Hide those icons too while tucked away** there: tucked away, macOS then hides that app as well (no «); open, Tuck uses the divider, so its icons show.

A few macOS 27 details Tuck works around: clicks on menu bar icons arrive without their modifier keys (so ⌥-click reads the keyboard directly), freshly created icons report no position for about 0.3 s (so launch waits for real ones), and scroll events never reach menu bar icons.

## Troubleshooting

Start with **Check for Problems** in Settings → About. It looks for the usual causes below and offers a one-click fix where there is one.

Tuck's menu (the lifebuoy), Settings → About and `tuck://help` all open this section.

### Nothing tucks away: the divider is right of the arrow

The divider ( | ) must sit left of the arrow; the other way round, tucking away would push the arrow off too, so Tuck refuses and says so in its menu, its tooltip and Settings → Hiding. Choose **Reset Arrow and Divider** there (or `open tuck://reset-layout`): Tuck makes its arrow and divider afresh and macOS puts them back in order, without touching your other icons. Or hold ⌘ and drag the divider left of the arrow yourself.

It usually happens when Tuck starts while another menu bar hider (Ice, Bartender, Hidden Bar, a second copy of Tuck) is tucked away: macOS puts Tuck's new icons behind it. Open the other one first, then start Tuck.

### Tucked icons show at the far left, or a « appears

- **On macOS 27**, macOS shows icons that don't fit behind a « button of its own. Tuck avoids it by asking macOS to take tucked icons off the bar (**Settings → Displays → Take tucked icons off the menu bar**), which needs Accessibility: Settings → Displays says when it's waiting for it. While a camera or microphone is on, Tuck lets go so the indicator stays, and the « can come back until the call ends.
- **On a display without a notch**, turn on **Settings → Displays → Fill the menu bar on displays without a notch** (also needs Accessibility), so the divider is sized to the front app's menu.
- Still visible on some display? Set the divider's width by hand: see the expert keys under [Settings](#settings).

### One app's icons stay, or macOS hides icons it shouldn't

Some apps can't stay on the menu bar while macOS takes the others off (iStat Menus before 7.5.1, for one). Tuck notices within half a second, switches to its divider and names the app in Settings → Displays. Updating that app usually fixes it; then press **Try Again**. Or turn on **Hide those icons too while tucked away**: tucked away, macOS hides that app as well; open, it shows.

### I can't find the arrow

Behind the notch, or pushed off by a crowded bar: open Tuck again from Finder, Spotlight or Raycast and Settings comes up. From there, tuck a few icons away, or try **Settings → Appearance → Icon spacing → Compact**.

### Accessibility is on, but Tuck says it isn't

The old entry in System Settings can stay switched on but do nothing (after coming from 1.3.0 or earlier, or running your own build). **Settings → Tucked Icons → Repair Permission** removes it and asks again.

### A shortcut does nothing

Another app probably has it: Settings says so when macOS itself uses one, but other apps' shortcuts can't be seen. Pick a different one in Settings → General.

### Tuck can't update itself

Settings → General says why. Usually Tuck is running from the download: move it to Applications. A copy installed with Homebrew updates in place, or with `brew upgrade --cask twodxme/tap/tuck`.

### Something else

**Settings → About → Copy Diagnostics**, then paste it into [an issue](https://github.com/twodxme/macos-tuck/issues), as below.

## Reporting a problem

**Settings → About → Copy Diagnostics** copies a short report to paste into [an issue](https://github.com/twodxme/macos-tuck/issues): Tuck's and macOS's versions, your display setup, where each menu bar item sits (named only as Tuck's, macOS's or an app's), the settings you've changed, Tuck's state, and its log from the last ten minutes. It has no icon or app names and nothing personal, and Tuck sends nothing: you paste it yourself, so you can read it first.

## Develop

```bash
swift build
scripts/test.sh                 # swift-testing (Swift 6 language mode), works with only the CLT installed;
                                # also draws the menu's states to .build/menu-snapshots/ to look over
scripts/make-signing-cert.sh    # once: the release signing certificate (see below)
scripts/strings.py              # after changing UI text: regenerate Resources/*.lproj
                                # from scripts/translations.py (--check: what's missing)
scripts/build-app.sh --dev      # "Tuck Dev": runs next to an installed Tuck (own settings,
                                # own menu bar items, tuck-dev:// links, orange arrow)
scripts/install-local.sh        # build, sign with ~/tuck-signing and install to /Applications
scripts/make-icon.sh            # redraw Resources/AppIcon.icns from scripts/make-icon.swift
scripts/make-trust-card.sh      # redraw the privacy card in docs/
/usr/bin/log stream --level info --predicate 'subsystem == "com.twodxme.tuck"'
```

The log shows every state change (`mode open`, `mode collapsed`, `mode all`) and why a collapse was refused.

To release, add notes under `## Unreleased` in CHANGELOG.md as you go, then run `scripts/release.sh 1.4.3` (`--dry-run` checks and tests without changing anything). It checks that `main` is clean and pushed and the version is new, runs the tests, sets the version, commits, and pushes a `v1.4.3` tag. The tag makes GitHub Actions test, build, sign, and publish a release with `Tuck.zip` and its SHA-256. The script waits for that, then bumps the [tap's cask](https://github.com/twodxme/homebrew-tap/blob/main/Casks/tuck.rb): it merges the pull request the workflow opened, or opens and merges one itself if `TAP_TOKEN` isn't set.

Repository secrets the release uses:

| Secret | What for |
|---|---|
| `SIGNING_CERT_P12`, `SIGNING_CERT_PASSWORD` | Tuck's self-signed certificate, from `scripts/make-signing-cert.sh` (run once, keep the .p12 offline). Same signature every release, so Accessibility permission survives updates. Without it, builds are ad-hoc signed. |
| `UPDATE_SIGNING_KEY` | **Required.** Tuck's Ed25519 update key, from `swift scripts/update-key.swift generate`; its public half is `Updater.updatePublicKey`. Each release zip is signed with it, and Tuck installs an update in place only if the signature checks out. Keep a copy offline: a new key means installed copies stop accepting updates until people install one by hand. |
| `TAP_TOKEN` | A fine-grained token with Contents and Pull requests write access to `twodxme/homebrew-tap` only, for the cask pull request. Without it, `scripts/release.sh` opens the pull request from your machine instead. |

Actions are pinned by commit SHA; Dependabot proposes updates monthly.

## License

MIT

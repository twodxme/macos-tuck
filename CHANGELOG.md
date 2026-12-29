# Changelog

Each release's section here becomes its notes on GitHub (and in Tuck's
update prompt, through Release Notes). Add to **Unreleased** as you go;
the release workflow publishes the section matching the tag.

## Unreleased

- **Tucked icons as a grid.** Turn on **Show tucked icons as a grid in Tuck's menu** (Settings → Tucked Icons) to see tucked icons as rows of app icons instead of names, up to 28 at a glance. Point at one for its name; click to open it. New icons get a dot.
- **Check for Problems watches memory.** If Tuck ever uses far more memory than its usual 25 MB, Check for Problems says so and offers **Restart Tuck**. Copy Diagnostics now includes Tuck's memory use too.

## 1.4.23

- **No more slow memory growth.** Watching for a camera or microphone made macOS keep a little memory every time an app started or stopped using audio, so Tuck grew from about 25 MB to over 60 MB in two weeks. It now stays flat.

## 1.4.22

- **Polish.** Clearer wording throughout Settings and Tuck's menu: no more "1 minutes" or "1 icons", setting names in quotes where they're mentioned, and the same names for the same things.
- **What's new in your language.** In languages other than English, the menu's What's New card shows the title and the link, not English bullets.
- Under the hood: an icon shown for a while is tucked away again even if a layout was moving icons at that moment; Tuck stops watching the arrow once the menu bar fill ends; changing a nickname, update or menu-tip setting no longer re-applies the whole menu bar; the update check accepts only plain version numbers.

## 1.4.21

- **Layouts move icons a little faster.** After each move Tuck goes on as soon as the menu bar has settled, instead of always waiting half a second.
- **What's new after an update.** Once Tuck has updated, its menu shows the new version's highlights once, with **See What's New** for the full notes. Settings → General.

## 1.4.20

- **Nicknames for icons.** Click a tucked icon's name in Settings → Tucked Icons and type a better one; Tuck's menu, Quick Open and tips use it. Clear it to go back.
- **Switch layouts with a Focus.** A new **Switch with a Focus…** button under *Change by itself* opens step-by-step instructions using the Shortcuts app.
- **Icons with live readings are remembered.** iStat Menus' "CPU 13%" and the like kept losing their layouts, shortcuts and counts as the number changed; Tuck now leaves numbers out when it recognizes an icon. Ones saved before carry over.
- **Check for Problems.** A button in Settings → About looks for the usual reasons Tuck misbehaves (the « setting off for an app macOS can't keep, the arrow and divider swapped, missing Accessibility, another hider running, a clashing shortcut) and offers a one-click fix for each.
- **Auto-hide waits a moment after you move away.** Once the pointer leaves the menu bar or a menu closes, Tuck waits two seconds more before tucking away. Settings → Hiding.
- Under the hood: tests for how a call pauses hiding, and the two largest files split up.

## 1.4.19

- **Clean Bar while mirroring your screen.** Mirror to a projector or TV and every app's icon leaves the bar by itself; stop and they come back. Settings → Displays.
- **New rule: on battery power.** *Change by itself* can switch to a layout when you unplug, and back when you plug in.
- **Tuck's menu explains the « during calls.** While a camera or microphone is on, macOS needs its indicator on the bar, so Tuck lets the « back; the menu now says so. Settings → Displays.

## 1.4.18

- **Tuck's icon at the top of Settings always has rounded corners.** Run from some places, macOS handed it over square.
- README: settings listed by section, as Settings shows them, and fresh screenshots of Settings and the menu.

## 1.4.17

- **Settings has a Layouts section.** Saved layouts and the rules that switch between them moved there from Tucked Icons, which is now one screen. ⌘1 to ⌘7 switch sections.
- **Settings polish:** controls line up on the right of their rows; Show for a while reads like Tuck away's delay; Forget has its own row under both suggestions; the notch warning explains itself; a new layout's name field says what to type; Add Rule has its own row; Hiding's last section is called Arrow and divider.

## 1.4.16

- **Settings → About is no longer cut off at the top and bottom.** It scrolls like the other sections, and its buttons sit on two rows so longer translations fit.

## 1.4.15

- **Clean Bar** (macOS 27): one click in Tuck's menu, or `tuck://clean`, takes every app's icon off the menu bar for presenting or sharing your screen; macOS's own stay. Bring Icons Back, or opening Tuck, ends it.
- **Hide macOS's own icons too** (macOS 27, new setting, on): Wi-Fi, battery, the clock and the like, ⌘-dragged left of the divider, now leave the bar while tucked away. macOS kept them before.
- **Show the front app's icons while tucked away** (macOS 27, new setting, off): the app you're using shows its own tucked icons, without moving anything.
- **Show for a while**: a timer button beside each tucked icon in Tuck's menu brings it out for 10 minutes (adjustable), then tucks it away again.
- **Tidy up once a week**: applies a chosen layout again every seven days, so icons dragged across since go back.

## 1.4.14

- **Change by itself.** Rules under Settings → Tucked Icons → Layouts apply a saved layout when a display other than the Mac's own is connected, when an app is open, or between two times of day, with a layout for when nothing matches. Tuck waits while a mouse button is down, since moving icons borrows the pointer.
- **Layouts in Tuck's menu**, one click each (new setting, on).
- **Suggest tucking icons you never click.** Tuck notes which menu bar icon each click lands on, and offers to tuck away shown icons not clicked in a month (new setting, on, needs tracking; nothing leaves your Mac).
- **Icons behind the notch are named**, with a Tuck Away button that moves them left of the divider.
- **Switching from Hidden Bar, Ice or Dozer**: Settings → General finds the icons the other app hides, quits it and tucks the same icons away (and takes Hidden Bar's delay and always-hidden setting).
- **Backup**: Settings → General saves your settings, layouts and rules to a file, and loads them on another Mac.

## 1.4.13

- **Troubleshooting.** Tuck's page on GitHub has a Troubleshooting section for the problems people run into: the divider on the wrong side, a « at the left, an app that can't stay on the menu bar, a lost arrow, Accessibility that stopped working, a dead shortcut, updates. Tuck's menu (the new lifebuoy button), Settings → About and `tuck://help` open it in your browser, and the notices in Settings → Hiding and Displays have a Learn More button that opens the right entry.

## 1.4.12

- **Reset Arrow and Divider works on macOS 27.** macOS 27 remembers where menu bar icons go in a store of its own, which Reset couldn't clear, so the arrow and divider stayed the wrong way round. Reset now gives them new names, and macOS places them in order as it does new icons.
- **Tuck no longer says its divider is on the wrong side when its icons are simply off screen.** Started while another menu bar hider (Ice, Bartender, Hidden Bar, a second copy of Tuck) is tucked away, macOS puts Tuck's new icons behind it. Tuck now waits for them to come on screen, then checks the layout and tucks away as usual, instead of refusing with a tip to drag the divider.

## 1.4.11

- **Updates must carry Tuck's update signature.** If the signature file is missing or can't be fetched, Tuck no longer falls back to checking the certificate alone; it stops and says so.
- **If macOS turns down hiding tucked icons, Tuck stops asking again and again.** It uses its divider, says so in Settings → Displays with a Try Again button, and asks again the next time you open or tuck away.
- **Untucking two icons quickly, or untucking during a layout, no longer mixes up the moves.** Icons move one at a time.
- **Tuck no longer tucks itself away in the middle of applying a layout.**
- **After Reset Layout, Tuck again notices icons coming and going right of the arrow** when filling the menu bar.
- **An update can't start twice**, and if Tuck can't restart itself after updating, it stays open and asks you to reopen it instead of quitting.
- **Checking an update no longer freezes the menu bar** while it hashes and verifies the download.
- **The arrow's tooltip says right-click opens Tuck's menu** (it said Settings).
- **"Take tucked icons off the menu bar" has its own section in Settings → Displays**, since it works on every display, not only ones without a notch.
- **French and Spanish say "1 rangée" and "1 recogido"**, not "1 rangées" and "1 recogidos".
- **Opening Tuck asks the apps about their menu bar icons once, not twice**, when it both lists tucked icons and hides with macOS.
- **Copy Diagnostics no longer freezes the menu bar** while it reads Tuck's log.
- **VoiceOver can open Tuck's menu** from the arrow's actions, and reads the shortcut beside the main button and the time beside "Tuck away automatically".
- **⌘1 to ⌘6 switch between Settings' sections.**
- **Reset Layout is now Reset Arrow and Divider**, so it isn't confused with saved layouts (`tuck://reset-layout` still works). Buttons that open System Settings say so.
- **Translations read better**: whole sentences instead of pieces glued together, and VoiceOver's names for the dividers are translated.
- **More explanations are written under their switches**: fading the emoji, showing new icons, installing updates automatically (including why it's off, when it is), icon shortcuts, saving a layout and Copy Diagnostics.

## 1.4.10

- **Settings has a Displays section.** Staying open and filling the menu bar (for displays without a notch), and taking tucked icons off the menu bar (every display), moved there from Hiding, which is now shorter. When they need Accessibility, one notice at the top asks once, instead of a row under each switch.
- **What each of those switches does is written under it**, not only in a tooltip.
- **If the divider ends up right of the arrow, Settings → Hiding says so at the top**, with Reset Layout beside it, instead of at the bottom of the page.
- **The same names in the menu and in Settings:** Tuck away automatically, Tuck away on app switch, Always-hidden section. "Start open" is now "Show tucked icons at launch", and "Fade it while open" is "Fade the emoji while open".
- **An app that can't stay on the menu bar is named as people know it**: "iStat Menus", not its helper's name, "iStat Menus Menubar".
- **Tucked Icons shows what tracking gives you** while it's off: the count, the list, icon shortcuts and layouts.
- **About lists every tuck:// link** with what it does and a button that copies its command.
- **Updates says when Tuck last checked**, and in plain words why a copy can't update itself (move it to Applications).
- **Fixed: Copy brew Command copied `brew upgrade --cask tuck`**, Homebrew's other app called Tuck. It now copies `brew upgrade --cask twodxme/tap/tuck`.
- Section titles in Settings look like macOS's own: bold, not small pink capitals.

## 1.4.9

- **Settings → Hiding is easier to scan.** What only matters on a display without a notch (staying open, taking tucked icons off the menu bar, filling the menu bar) has its own section, Displays without a notch. When filling the menu bar has nothing to do, that's said under its switch instead of in a row of its own.
- **A preview of the arrow** in Settings → Appearance, tucked away and open, so a new style or emoji shows before you look up.
- **The emoji arrow fades while Tuck is open** (new setting, on by default), since an emoji doesn't turn around like the arrow. Its field in Settings now looks like one.

## 1.4.8

- **An emoji for the arrow.** Settings → Appearance → Arrow has a new Emoji choice: type or choose any emoji (or character) and it stands in for the arrow, in the menu bar and in Tuck's menu. Pick an arrow style to go back.

## 1.4.7

- **When macOS can't keep an app's icons** (iStat Menus 7.3: 7.5 is announced but not out yet), Settings → Hiding now offers **Hide those icons too while tucked away**, off by default. On, tucked away, macOS hides that app along with the tucked ones, so no « appears; open, Tuck uses the divider, so its icons show as usual.

## 1.4.6

- **No more « at the far left on macOS 27.** Tucked icons were pushed past the divider, so macOS 27 counted them as not fitting and showed its own « button for them at the left end of the icons: right after the app menu on a display without a notch. Now Tuck asks macOS to keep only the shown apps' icons on the menu bar (the visibility restriction macOS uses for exam mode), so nothing overflows and no « appears, on any display. New setting, on by default: **Take tucked icons off the menu bar** (Settings → Hiding), with a line saying what it's doing. Needs Accessibility, to see whose icons are shown; otherwise, and on older macOS, Tuck uses the divider as before.
- macOS keeps or hides an app's icons together, and of its own keeps the clock, Control Center, battery, Wi-Fi, Bluetooth, sound, displays, keyboard and screen mirroring. Focus, Now Playing and Live Activities leave the bar while tucked away. The camera and microphone indicator would too, so Tuck uses the divider whenever a camera or microphone is on.
- Every tuck-away is checked: if macOS hid icons that should show (an app it can't identify, like iStat Menus before 7.5.1), Tuck switches back to the divider within half a second, names the app in Settings and waits for that app to update (or for Try Again).
- Copy Diagnostics reports the restriction's state.

## 1.4.5

- Fixed: on a display without a notch, the menu bar could flicker, with the arrow's blank space appearing and disappearing every second, on every display. 1.4.4's change to VoiceOver's outline of the arrow made Tuck misread its own arrow; that change is undone. Tuck also no longer re-measures after its own layout changes, and won't undo a change it just made for the same menu, so a misreading can't loop again.

## 1.4.4

- Settings → Hiding shows what the menu bar fill is doing under its switch: sizing the divider, not needed on a display with a notch, or needing Accessibility (with a button to grant it).
- VoiceOver outlines just the arrow, not the blank space beside it on a display without a notch.
- Less work while tucked: other apps' menus are read every few minutes, or when an app Tuck hasn't seen comes forward, instead of at every measure.
- CI checks `scripts/release.sh` (ShellCheck, and a dry run on main).

## 1.4.3

- On a display without a notch, the always-hidden section's divider is sized to the front app's menu too, so an app with a long menu no longer brings always-hidden icons back while Tuck is open.
- Tuck measures the menu bar again when icons right of the arrow come or go, and when a window opens or comes forward in the front app (its menu may change length), not only on app switches. No polling.
- **Layout shortcuts**: give a saved layout ⌃⌥⇧1 to ⌃⌥⇧9 (Settings → Tucked Icons → Layouts) to apply it with one keypress.
- VoiceOver, Full Keyboard Access and other Accessibility presses on the arrow now open and close Tuck; before, they did nothing.
- `scripts/release.sh <version>`: one command for a release, Homebrew cask included.

## 1.4.2

- Switching to an app with a longer menu on a display without a notch: Tuck now resizes the divider straight away from menu widths it already knows, instead of measuring the bar first, so tucked icons barely flash at the left.
- Copy Diagnostics lists where each menu bar item sits (as Tuck's, macOS's or "app", never by name) and the fill's state, for reports about icons in the wrong place.
- Translations reviewed: German uses "Sie" throughout, Spanish no longer uses "guardar" (Save) for tucking, and Apple's own terms in every language.

## 1.4.1

- On a display without a notch, tucked icons no longer show up at the far left of the menu bar. Before, they sat in view beside a short app menu, and an app with a long menu (a browser, say) made macOS drop the divider so every icon came back. While tucked away there, Tuck now sizes the divider to the front app's menu, and the arrow fills any space left over (Settings → Hiding → Fill the menu bar on displays without a notch; needs Accessibility).
- Updating no longer leaves a copy of the download in the temporary folder.
- Layouts: one applies at a time, and Tuck tucks away again afterwards if it was tucked before.

## 1.4.0

- **Updates.** Settings → General → Updates: Check Now, plus automatic checks and installs, both off by default. Tuck stays off the network unless you ask, and checks GitHub's releases page rather than its rate-limited API. Updates install in place only if signed with Tuck's update key (Ed25519), on top of the published checksum. Copies installed with Homebrew update in place too. This is the first release that later versions can install by themselves.
- **Signed with Tuck's own certificate.** From this release on, macOS keeps Tuck's Accessibility permission across updates. (Coming from 1.3.0 or earlier, grant it once more: Settings → Tucked Icons → Repair Permission.)
- **First-run guide.** New installs get a card under the divider showing the ⌘-drag, with Tuck held open until you've got it. Settings → Hiding → Show Me brings it back.
- **Copy Diagnostics** (Settings → About, or `tuck://diagnostics`) for bug reports: versions, displays, changed settings, recent log. No icon names, nothing sent.
- **Layouts** *(experimental)*: save which icons are tucked as Work, Home and so on, and apply one from Settings or `tuck://layout/<name>` (from a Shortcuts automation, say, on a Focus).
- **Languages.** German, French, Spanish, Japanese and Simplified Chinese, following the Mac's language.
- **Accessibility.** VoiceOver hears which icon each row, button and shortcut picker is for.
- More than ten tucked icons: the menu's list ends with "and N more…", opening the full list.
- New links: `tuck://reset-layout`, `tuck://guide`, `tuck://diagnostics`, `tuck://layout/<name>`.
- **Tuck Dev** (`scripts/build-app.sh --dev`): a build that runs next to an installed Tuck.

## 1.3.0

- Opening Tuck again shows Settings, the way back when the arrow is out of reach.
- Reset Layout puts the arrow and divider back in order.
- New icons: when a menu bar app Tuck hasn't seen launches, Tuck peeks and marks its icon *New*.
- Per-icon shortcuts (⌃⌥1–9), a custom shortcut (`customHotKey`), a notch warning, and untuck suggestions from local open counts.
- Stay open on displays without a notch; the divider width follows the menu bar between displays.
- Shortcuts warn when macOS uses the same one; `defaults write` changes apply live.
- Fixes: Untuck and Open pick the right icon when an app has several; settings save only what you changed; launch works on a display left of the main one.
- Swift 6, hardened runtime, Repair Permission, actions pinned by SHA.

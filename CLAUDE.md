# Tuck (macOS menu bar app)

Swift package, built with the Command Line Tools only (no Xcode). Repo: twodxme/macos-tuck.
The running session log is in `.remember/` (the remember plugin); this file holds what doesn't change.

## Rules
- **Every behavior change gets a setting.** Add it to `Settings.swift` (`Key.all`, load, save),
  the Settings window, the round-trip test in `SettingsTests.swift`, and the README.
- **Keep the README honest**: only promise what the app does today.
- **Commit, push and release only when the user asks.** "release" means run the release script below.
- **Never delete `~/tuck-signing`** (signing certificate, update key, a 1.3.0 backup) until the user
  confirms in so many words that their backup is done.
- Homebrew has a different app called `tuck`; always write the cask as `twodxme/tap/tuck`.

## Commands
- Tests: `scripts/test.sh`
- Strings: `python3 scripts/strings.py` after changing user-facing text; translations (5 languages)
  live in `scripts/translations.py`; `python3 scripts/strings.py --check` must pass.
- Build: `scripts/build-app.sh` (`--dev` builds `Tuck Dev.app`: bundle `com.twodxme.tuck.dev`,
  `tuck-dev://` links, runs next to the installed Tuck).
- Install on this Mac: `scripts/install-local.sh` (signs with `~/tuck-signing`, so Accessibility
  permission survives the update).
- Release: add a `## Unreleased` section to `CHANGELOG.md` first, then
  `RELEASE_TRAILER="Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" scripts/release.sh X.Y.Z`.
  It tests, tags, waits for the release workflow and bumps the Homebrew cask. Watch CI with `gh run watch`.
- Logs: `/usr/bin/log show --info --last 10m --predicate 'subsystem == "com.twodxme.tuck"'`

## macOS 27 notes
- The « overflow button at the left of the menu bar comes from MenuBarAgent. Tuck avoids it with
  macOS's visibility restriction (`MenuBarRestriction.swift`, MenuBarClient's
  `MBAssessmentModeConfiguration`): an allow list of bundle IDs plus system items 0–8.
- Apps macOS can't keep under the restriction (iStat Menus 7.30, `com.bjango.istatmenus.status`, until 7.5)
  are found by width (`Concealment.suspects`) and remembered in the `restrictionBlocked` default.
  `hideUnkeepable` hides them too while tucked away; the user has it on.
- macOS 27 saves menu bar item positions in `~/Library/Group Containers/com.apple.MenuBar/.../com.apple.MenuBar.plist`
  (`TrailingItemPreferredPositions`, `status:<bundle ID>::<autosave name>`, distance from the right), not in the
  app's own `NSStatusItem Preferred Position` defaults. Reset renames Tuck's items (`itemGeneration`) to escape them.
- Running Tuck and Tuck Dev together: whichever starts while the other is tucked away gets its items placed
  behind the other's divider, and macOS can then show them the wrong way round. Open the other one first.
- Accessibility positions go stale while a restriction is held: measure Tuck's own window frame instead.
- To see the Settings window without Screen Recording permission, render views with
  `cacheDisplay` in a Dev build (temporary code; remove it afterwards).

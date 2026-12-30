# persutils

Small macOS utilities, one folder per app, and web tools in `web/`.
These rules cover `web/` too, except as listed in `web/AGENTS.md`.

## Platform
- macOS 27 on Apple silicon only.
- App builds run locally. GitHub workflows use Linux runners only.
- Workflows use only tools already on the runner. External actions are blocked.
- GitHub builds and releases Jellyfin Caffeinate. Raise `Version` in its project
  file with every change.

## Scope
- Make one small, approved change at a time.
- Change only the files the approved change needs.
- Stop after 3 failed attempts at one problem and report the evidence.

## Code
- Use the first simple solution that works.
- No third-party dependencies.
- Approved exception: Jellyfin Caffeinate compiles against `Jellyfin.Controller`,
  which is not shipped.
- No network connections, including localhost, without prior approval.
- Approved exception: Aired reads the user's feed over HTTPS, and only
  `aired/Sources/Aired/feed.swift` may connect.
- Apps keep keys and tokens in Keychain only, never in code, settings files,
  logs, errors or tests.
- Keep every file under 300 lines and agent instruction files under 200.
- Write code that needs no comments. Comment only what cannot be made obvious.
- Check platform behaviour against current official documentation.
- Follow Apple's developer documentation and Human Interface Guidelines.
- Approved exception: Monitor reads the undocumented memory pressure level
  `kern.memorystatus_vm_pressure_level`.
- Build, test and install Monitor with `sh monitor/build.sh`.
- Build, test and install Aired with `sh aired/build.sh`.
- After changing sampling or drawing in Monitor, restart it and run
  `sh monitor/measure.sh` with the menu closed.

## Visibility
- Run nothing the user cannot see. Pause when the menu bar item is not shown
  or the display sleeps.
- Approved exception: Jellyfin Caffeinate runs inside Jellyfin with no icon.
- Approved exception: Monitor may keep sampling behind the menu bar overflow
  button, which cannot be detected.
- Approved exception: Monitor may keep sampling while the menu bar is hidden
  in full screen, or while the screen is locked but still on.
- Approved exception: Aired may check its feed when the display wakes while its
  icon is behind the menu bar overflow button, which cannot be detected.

## Privacy
- No personal information in code, commits, branches or pull requests.
- Commit as `persutils <noreply@persutils.invalid>` with `TZ=UTC`.
- Squash merges on `main` show the publishing app's bot as author.
- Commits and pull requests have a heading only, with no body.
- No tool attribution, co-author trailers, session links or conversational text.

## Contents
- Only code, required build and workflow configuration, and agent files.

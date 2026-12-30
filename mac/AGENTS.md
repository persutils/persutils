# mac

Small macOS utilities. Run the commands below from the repository root.

## Platform
- macOS 27 on Apple silicon only.
- App builds run locally.
- Follow Apple's developer documentation and Human Interface Guidelines.
- Apps keep keys and tokens in Keychain only.

## Visibility
- Pause when the menu bar item is not shown or the display sleeps.

## Monitor
- Build, test and install with `sh mac/monitor/build.sh`.
- After changing sampling or drawing, restart it and run
  `sh mac/monitor/measure.sh` with the menu closed.
- Approved exception: it reads the undocumented memory pressure level
  `kern.memorystatus_vm_pressure_level`.
- Approved exception: it may keep sampling behind the menu bar overflow button,
  which cannot be detected.
- Approved exception: it may keep sampling while the menu bar is hidden in full
  screen, or while the screen is locked but still on.

## Aired
- Build, test and install with `sh mac/aired/build.sh`.
- Approved exception: it reads the user's feed over HTTPS, and only
  `mac/aired/Sources/Aired/feed.swift` may connect to it.
- Approved exception: it searches TMDB over HTTPS for a show that has no folder,
  sending only the show's name and the key, and only
  `mac/aired/Sources/Aired/tmdb.swift` may connect to it.
- Approved exception: it may check its feed when the display wakes or the user
  switches back while its icon is behind the menu bar overflow button, which
  cannot be detected.
- Approved exception: it may file finished episodes while its icon is behind the
  menu bar overflow button, which cannot be detected.

## Jellyfin Caffeinate
- GitHub builds and releases it. Raise `Version` in its project file with every
  change.
- Approved exception: it compiles against `Jellyfin.Controller`, which is not
  shipped.
- Approved exception: it runs inside Jellyfin with no icon.

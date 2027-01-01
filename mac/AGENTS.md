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
- Approved exception: it reads the feeds the user adds over HTTPS, and only
  `mac/aired/Sources/Aired/feed.swift` may connect to them.
- Approved exception: it searches TMDB over HTTPS when the user opens the show
  picker or searches in it, sending only the search text and the key. When the
  user opens the review window, it also searches for the names of shows without
  a folder. It loads the posters of the shows found from `image.tmdb.org`. Only
  `mac/aired/Sources/Aired/tmdb.swift` may connect to either.
- Approved exception: it may check its feeds and TV folder when the display wakes
  or the user switches back while its icon is behind the menu bar overflow
  button, which cannot be detected.
- Rename or move videos only after the user approves a list of each one before
  and after.

## Jellyfin Caffeinate
- GitHub builds and releases it. Raise `Version` in its project file with every
  change.
- Approved exception: it compiles against `Jellyfin.Controller`, which is not
  shipped.
- Approved exception: it runs inside Jellyfin with no icon.

# persutils

Small macOS utilities. One folder per app.

## Platform
- macOS 27 on Apple silicon only.
- App builds run locally. GitHub workflows use Linux runners only.
- Workflows use only shell and `git`. External actions are blocked.

## Scope
- Make one small, approved change at a time.
- Change only the files the approved change needs.
- Stop after 3 failed attempts at one problem and report the evidence.

## Code
- Use the first simple solution that works.
- No third-party dependencies.
- No network connections, including localhost, without prior approval.
- Keep every file under 300 lines and agent instruction files under 200.
- Write code that needs no comments. Comment only what cannot be made obvious.
- Check platform behaviour against current official documentation.

## Privacy
- No personal information in code, commits, branches or pull requests.
- Commit as `persutils <noreply@persutils.invalid>` with `TZ=UTC`.
- Commits and pull requests have a heading only, with no body.
- No tool attribution, co-author trailers, session links or conversational text.

## Contents
- Only code, required build and workflow configuration, and agent files.

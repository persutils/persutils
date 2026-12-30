# persutils

Mac apps in `mac/` and web tools in `web/`, one folder per app.
These rules cover both. Each folder's `AGENTS.md` adds its own.

## Workflows
- GitHub workflows use Linux runners only.
- Workflows use only tools already on the runner. External actions are blocked.

## Scope
- Make one small, approved change at a time.
- Change only the files the approved change needs.
- Stop after 3 failed attempts at one problem and report the evidence.

## Code
- Use the first simple solution that works.
- No third-party dependencies, except those approved in a folder's `AGENTS.md`.
- No network connections, including localhost, without prior approval.
- Never put keys or tokens in code, settings files, logs, errors or tests.
- Keep every file under 300 lines and agent instruction files under 200.
- Write code that needs no comments. Comment only what cannot be made obvious.
- Check platform behaviour against current official documentation.
- Run nothing the user cannot see, except as approved in a folder's `AGENTS.md`.

## Privacy
- No personal information in code, commits, branches or pull requests.
- Commit as `persutils <noreply@persutils.invalid>` with `TZ=UTC`.
- Squash merges on `main` show the publishing app's bot as author.
- Commits and pull requests have a heading only, with no body.
- No tool attribution, co-author trailers, session links or conversational text.

## Contents
- Only code, required build and workflow configuration, and agent files.

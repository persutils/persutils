# web

DeskLamp searches the text of PDF files. It is one self-contained page, opened
from a file in Edge or Chrome. The code goes in `web/desklamp/`.

## Differences from the root rules
- The macOS and Apple guideline rules do not apply. Follow MDN, Microsoft Edge
  documentation, Fluent 2 and WCAG 2.2 AA.
- Approved exception: DeskLamp ships with PDF.js and MiniSearch, built into the
  page and pinned to exact versions.
- Approved exception: Playwright, axe-core and TypeScript are used for testing
  only and are not shipped.
- GitHub builds and tests DeskLamp. Nothing is installed on the Mac for it.

## DeskLamp
- The page makes no network connections. Never add fetches, remote fonts,
  analytics or other origins to its content security policy.
- It must work when opened from a file, with documents and the index file in a
  synced folder that can be offline or locked.
- Never drop indexed text or corrections because a file could not be read.
- Never save over an index file that did not load.
- Only one window works at a time.
- Raise `FORMAT` when a change alters what is indexed.
- Test content is invented and generic. Never use text, names or codes from
  real documents.

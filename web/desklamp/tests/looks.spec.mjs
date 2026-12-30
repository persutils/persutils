import { test, expect } from '@playwright/test';
import { join } from 'node:path';
import { withLibrary, PAGE, openSettings, ready, search } from './helpers.mjs';

withLibrary();

test('the filter and search in menus open under their own buttons, without scrolling sideways', async ({ page }) => {
  await ready(page);
  for (const [button, pop] of [['#addfilter', '#filter-pop'], ['#scope', '#scope-pop']]) {
    await page.locator(button).click();
    const [b, p] = await Promise.all([page.locator(button).boundingBox(), page.locator(pop).boundingBox()]);
    // Left edges line up, unless that would push the menu past the window edge.
    expect((p?.x ?? 0) <= (b?.x ?? 0) + 2 && (p?.x ?? 0) + (p?.width ?? 0) <= 1280).toBe(true);
    expect((p?.y ?? 0) >= (b?.y ?? 0) + (b?.height ?? 0)).toBe(true);
    expect(await page.locator(pop).evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true);
    await page.keyboard.press('Escape');
  }
});

test('opening the filter or search in menu closes the other one', async ({ page }) => {
  await ready(page);
  await page.locator('#addfilter').click();
  await expect(page.locator('#filter-pop')).toBeVisible();
  await page.locator('#scope').click();
  await expect(page.locator('#scope-pop')).toBeVisible();
  await expect(page.locator('#filter-pop')).toBeHidden();
  await expect(page.locator('#addfilter')).toHaveAttribute('aria-expanded', 'false');
  await page.locator('#addfilter').click();
  await expect(page.locator('#filter-pop')).toBeVisible();
  await expect(page.locator('#scope-pop')).toBeHidden();
  await expect(page.locator('#scope')).toHaveAttribute('aria-expanded', 'false');
  await page.keyboard.press('Escape');
  await expect(page.locator('#filter-pop')).toBeHidden();
  await expect(page.locator('#q')).toBeFocused();
});

for (const scheme of ['light', 'dark']) {
  test(`has no WCAG 2.2 AA problems (${scheme})`, async ({ page }) => {
    await page.emulateMedia({ colorScheme: scheme });
    await page.goto(PAGE);
    await expect(page.locator('#setup')).toBeVisible();
    await page.addScriptTag({ path: join(import.meta.dirname, '..', 'node_modules', 'axe-core', 'axe.min.js') });
    const onWelcome = await page.evaluate(() => window.axe.run(document, { runOnly: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'] }).then((r) => r.violations.map((v) => `${v.id}: ${v.nodes.map((n) => n.target).join(' | ')}`)));
    expect(onWelcome).toEqual([]);
    await page.reload();
    await ready(page);
    await search(page, 'weight');
    await page.addScriptTag({ path: join(import.meta.dirname, '..', 'node_modules', 'axe-core', 'axe.min.js') });
    const found = await page.evaluate(() => window.axe.run(document, { runOnly: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'] }).then((r) => r.violations.map((v) => `${v.id}: ${v.nodes.map((n) => n.target).join(' | ')}`)));
    expect(found).toEqual([]);
    await openSettings(page);
    await page.locator('.subs summary').click();
    const inSettings = await page.evaluate(() => window.axe.run(document, { runOnly: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'] }).then((r) => r.violations.map((v) => `${v.id}: ${v.nodes.map((n) => n.target).join(' | ')}`)));
    expect(inSettings).toEqual([]);
  });
}

for (const scheme of /** @type {const} */ (['light', 'dark'])) {
  test(`no blank white page box is ever shown (${scheme})`, async ({ page }) => {
    await page.emulateMedia({ colorScheme: scheme });
    await page.addInitScript(() => {
      /** @type {any} */ (window).blankSeen = 0;
      const tick = () => {
        const c = /** @type {HTMLCanvasElement | null} */ (document.getElementById('pv-canvas'));
        if (c && c.offsetWidth > 0) {
          const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
          let any = false;
          for (let i = 3; i < d.length; i += 4) if (d[i]) { any = true; break; }
          if (!any) /** @type {any} */ (window).blankSeen++;
        }
        requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
    });
    await ready(page);
    await expect(page.locator('#pv-canvas')).toBeHidden();
    await search(page, 'DX40112-228');
    await expect(page.locator('#pv-canvas')).toBeVisible();
    await search(page, 'oscillator');
    const before = await page.locator('#pv-head').textContent();
    await page.keyboard.press('ArrowDown');
    // The preview switches to the next page; then let a number of frames pass so a blank canvas would be seen.
    await expect(page.locator('#pv-head')).not.toHaveText(before ?? '');
    await page.evaluate(() => new Promise((done) => { let n = 0; const f = () => (++n < 60 ? requestAnimationFrame(f) : done(undefined)); requestAnimationFrame(f); }));
    expect(await page.evaluate(() => /** @type {any} */ (window).blankSeen)).toBe(0);
  });
}

test('first run shows one welcome step, with search hidden until a folder is chosen', async ({ page }) => {
  await page.goto(PAGE);
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Welcome to DeskLamp');
  await expect(page.locator('#pick')).toBeVisible();
  await expect(page.locator('#q')).toBeHidden();
  await expect(page.locator('#addfilter')).toBeHidden();
  await expect(page.locator('#count')).toBeHidden();
  await expect(page.locator('#setup input')).toHaveCount(0);
});

test('first run explains when the browser cannot choose folders', async ({ page }) => {
  await page.addInitScript(() => { delete Object.getPrototypeOf(window).showDirectoryPicker; delete window.showDirectoryPicker; });
  await page.goto(PAGE);
  await expect(page.locator('#pick')).toBeHidden();
  await expect(page.locator('#pick-unsupported')).toContainText('Microsoft Edge or Google Chrome');
});

test('placeholder shapes clear once content is shown and stop animating with reduced motion', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  const errors = await ready(page);
  await search(page, 'oscillator');
  await expect(page.locator('#results-sk')).toBeHidden();
  await expect(page.locator('#list')).not.toHaveAttribute('aria-busy', 'true');
  await page.locator('#settings-open').click();
  await expect(page.locator('#problems-count')).toHaveText('3');
  await expect(page.locator('#settings .sk')).toHaveCount(0);
  const anim = await page.evaluate(() => {
    const i = document.createElement('i');
    i.className = 'sk';
    document.body.append(i);
    return getComputedStyle(i).animationName;
  });
  expect(anim).toBe('none');
  expect(errors).toEqual([]);
});

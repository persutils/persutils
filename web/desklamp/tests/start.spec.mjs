import { test, expect } from '@playwright/test';
import { withLibrary, ready, search } from './helpers.mjs';

withLibrary();

test('the preview shows where the document is and copies that location', async ({ page }) => {
  await ready(page);
  await search(page, 'DX40112-228');
  const crumb = page.locator('#pv-head nav[aria-label="File location"]');
  await expect(crumb).toContainText('›');
  await expect(crumb.locator('[aria-current="page"]')).toHaveText(/\.pdf$/);
  await page.locator('#pv-head .copy-path').click();
  await expect(page.locator('#pv-head .copy-path')).toHaveText('Copied');
  expect(await page.evaluate(() => window.copied.at(-1))).toMatch(/ › .*\.pdf$/);
});

test('search can be limited to one folder, and the location breadcrumb sets it', async ({ page }) => {
  await ready(page);
  await search(page, 'check');
  await expect(page.locator('#results .group').first()).toBeVisible();
  await page.locator('#scope').click();
  await page.locator('#scope-pop button.item').nth(1).click();
  await search(page, 'bundle');
  await page.locator('#scope-pop button.item', { hasText: /^sub/ }).click();
  await expect(page.locator('#scope-name')).toHaveText('sub');
  await search(page, 'check');
  await expect(page.locator('#empty')).toHaveText('No results for “check” in sub.');
  await page.keyboard.press('Escape');
  await expect(page.locator('#scope-pop')).toBeHidden();
  await search(page, 'bundle');
  await expect(page.locator('#results .top')).toHaveAttribute('data-path', 'sub/Cable Layout.pdf');
  await page.locator('#scope').click();
  await page.locator('#scope-pop button.item', { hasText: /^Everything/ }).click();
  await expect(page.locator('#scope-name')).toHaveText('Everything');
  await search(page, 'check');
  await expect(page.locator('#empty')).toHaveText('');
  await search(page, 'bundle');
  await page.locator('#pv-head .crumb button.seg', { hasText: 'sub' }).click();
  await expect(page.locator('#scope-name')).toHaveText('sub');
});

test('recent searches and opened documents are offered again, and can be cleared', async ({ page }) => {
  await ready(page);
  await expect(page.locator('#start')).toBeHidden();
  await search(page, 'DX40112-228');
  await page.locator('#q').press('Enter');
  await page.locator('#q').fill('');
  await expect(page.locator('#results')).toHaveAttribute('data-q', '');
  await expect(page.locator('#start h2')).toHaveText(['Recently openedClear', 'Recent searchesClear']);
  await expect(page.locator('#start .doc')).toHaveCount(1);
  await page.locator('#q').focus();
  await expect(page.locator('#recent-pop .term')).toHaveText(['DX40112-228']);
  await page.locator('#recent-pop .term').click();
  await expect(page.locator('#q')).toHaveValue('DX40112-228');
  await expect(page.locator('#results .top')).toBeVisible();
  await page.locator('#q').fill('');
  await page.locator('#recent-pop .rm').click();
  await expect(page.locator('#start .chip')).toHaveCount(0);
});

test('each recent list on the start screen is cleared on its own', async ({ page }) => {
  await ready(page);
  await search(page, 'DX40112-228');
  await page.locator('#q').press('Enter');
  await page.getByRole('button', { name: 'Pin', exact: true }).click();
  await page.locator('#q').fill('');
  await expect(page.locator('#start h2')).toHaveText(['PinnedClear', 'Recent searchesClear']);
  await page.getByRole('button', { name: 'Clear recent searches' }).click();
  await expect(page.locator('#start h2')).toHaveText(['PinnedClear']);
  await expect(page.locator('#start .doc')).toHaveCount(1);
  await page.getByRole('button', { name: 'Clear pinned' }).click();
  await expect(page.locator('#start h2')).toHaveText(['Recently openedClear']);
  await page.getByRole('button', { name: 'Clear recently opened' }).click();
  await expect(page.locator('#start')).toBeHidden();
});

test('the search in counts follow the search words, and folders without matches are left out', async ({ page }) => {
  await ready(page);
  await page.locator('#scope').click();
  await page.locator('#scope-pop button.item').nth(1).click();
  await expect(page.locator('#scope-pop button.item', { hasText: /^sub/ })).toBeVisible();
  await search(page, 'bundle');
  await expect(page.locator('#scope-pop button.item', { hasText: /^sub/ })).toContainText('1');
  await search(page, 'zzzzqqqq');
  await expect(page.locator('#scope-pop button.item', { hasText: /^sub/ })).toHaveCount(0);
  await search(page, 'bundle');
  await expect(page.locator('#scope-pop button.item', { hasText: /^sub/ })).toBeVisible();
  await page.locator('#q').fill('');
  await expect(page.locator('#scope-pop button.item', { hasText: /^sub/ })).toBeVisible();
});

test('Ctrl+K jumps to the search box, and an empty search suggests what to try', async ({ page }) => {
  await ready(page);
  await page.locator('#settings-open').focus();
  await page.keyboard.press('Control+k');
  await expect(page.locator('#q')).toBeFocused();
  await search(page, 'zzzzqqqq');
  await expect(page.locator('#tips')).toContainText('Check the spelling');
  await expect(page.locator('#tips')).not.toContainText('only one folder');
  await search(page, 'oscillator');
  await expect(page.locator('#tips')).toBeHidden();
});

test('a document can be pinned to the start screen, and its reference copied', async ({ page }) => {
  await ready(page);
  await search(page, 'DX40112-228');
  await page.getByRole('button', { name: 'Copy reference' }).click();
  expect(await page.evaluate(() => window.copied.at(-1))).toMatch(/, page 3$/);
  await page.getByRole('button', { name: 'Pin', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Unpin' })).toHaveAttribute('aria-pressed', 'true');
  await page.locator('#q').fill('');
  await expect(page.locator('#results')).toHaveAttribute('data-q', '');
  await expect(page.locator('#start h2').first()).toHaveText('PinnedClear');
  await expect(page.locator('#start .doc')).toHaveCount(1);
});

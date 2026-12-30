import { defineConfig } from '@playwright/test';

export default defineConfig({
  testDir: 'tests',
  timeout: 60000,
  expect: { timeout: 15000 },
  fullyParallel: true,
  reporter: 'list',
  use: {
    browserName: 'chromium',
    actionTimeout: 10000,
    launchOptions: { executablePath: process.env.BROWSER || '/usr/bin/microsoft-edge' },
  },
});

const { test, expect } = require('@playwright/test');

const stats = 'https://appview.craftsky.social/v1/public/stats';

test('shows progress and moves to the next goal at the threshold', async ({ page }) => {
  await page.clock.install();
  let accounts = 1162;
  await page.route(stats, route => route.fulfill({ json: { accounts } }));
  await page.goto('/milestones');
  await expect(page.locator('.goals > .counter #count')).toHaveText('1,162');
  await expect(page.locator('.counter + ol')).toBeVisible();
  await expect(page.locator('#summary')).toHaveText('58.1% towards the next unlock');
  await expect(page.getByRole('progressbar')).toHaveJSProperty('value', 1162);
  await expect(page.locator('ol h2')).toHaveText([
    'Project Portfolios', 'Groups', 'Tutorial posts', 'Customisable profile borders',
  ]);
  for (const [index, goal] of [2000, 5000, 10000, 50000].entries()) {
    await expect(page.locator('li').nth(index)).toHaveAttribute('data-state', 'next');
    await expect(page.getByRole('progressbar')).toHaveJSProperty('max', goal);
    accounts = goal;
    await page.clock.fastForward(60000);
    await expect(page.locator('#count')).toHaveText(goal.toLocaleString('en-GB'));
    await expect(page.locator('[data-state="reached"]')).toHaveCount(index + 1);
  }
  await expect(page.getByRole('progressbar')).toHaveCount(0);
  await expect(page.locator('#summary')).toHaveText('100% · We’ve reached every goal!');
});

test('recovers from invalid stats on a narrow screen', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 640 });
  let accounts = null;
  await page.route(stats, route => route.fulfill({ json: { accounts } }));
  await page.goto('/milestones');
  await expect(page.locator('[data-state]')).toHaveCount(0);
  accounts = 0;
  await page.getByRole('button', { name: 'Try again' }).click();
  await expect(page.locator('#count')).toHaveText('0');
  await expect(page.locator('#summary')).toHaveText('0% towards the next unlock');
  await expect(page.locator('[data-state="next"]')).toContainText('2,000 accounts');
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
});

for (const reducedMotion of ['reduce', 'no-preference']) {
  test(`initial count and fill respect motion preference: ${reducedMotion}`, async ({ page }) => {
    await page.emulateMedia({ reducedMotion });
    await page.clock.install({ time: new Date('2026-01-01T12:00:00Z') });
    await page.clock.pauseAt(new Date('2026-01-01T12:00:10Z'));
    await page.route(stats, route => route.fulfill({ json: { accounts: 1200 } }));
    await page.goto('/milestones');
    await expect(page.locator('#spoken-count')).toHaveText('1,200');
    const count = page.locator('#count');
    if (reducedMotion === 'no-preference') {
      await expect(count).toHaveText('0');
      await page.clock.runFor(704);
      const partial = Number((await count.innerText()).replace(',', ''));
      expect(partial).toBeGreaterThan(0);
      expect(partial).toBeLessThan(1200);
      await expect(page.locator('.track')).toHaveCSS('--filled', `${100 * partial / 2000}%`);
      await page.clock.runFor(800);
    }
    const motion = await page.locator('.track').evaluate(track =>
      getComputedStyle(track, '::before').animationIterationCount);
    expect(motion).toBe(reducedMotion === 'reduce' ? '1' : 'infinite');
    await expect(count).toHaveText('1,200');
    await expect(page.locator('.track')).toHaveCSS('--filled', '60%');
  });
}

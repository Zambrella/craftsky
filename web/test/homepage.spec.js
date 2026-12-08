const { expect, test } = require('@playwright/test');

test.beforeEach(async ({ context }) => {
  await context.addInitScript(() => {
    localStorage.setItem('craftsky.analytics-consent', 'denied');
  });
});

async function expectAppLinksAboveFold(page) {
  const appLinks = page.getByRole('navigation', { name: 'Get CraftSky' });
  const destinations = {
    'Explore CraftSky': 'https://app.craftsky.social/',
    'Get it on Google Play': 'https://play.google.com/store/apps/details?id=social.craftsky.app',
  };
  const linkBounds = [];
  for (const [name, href] of Object.entries(destinations)) {
    const link = appLinks.getByRole('link', { name, exact: true });
    await expect(link).toHaveAttribute('href', href);
    await expect(link).toBeInViewport({ ratio: 1 });
    linkBounds.push(await link.boundingBox());
  }

  const appStoreBadge = appLinks.getByRole('img', { name: 'App Store', exact: true });
  const comingSoon = appLinks.getByText('Coming soon', { exact: true });
  await expect(appStoreBadge).toBeInViewport({ ratio: 1 });
  await expect(comingSoon).toBeVisible();
  expect(await appStoreBadge.evaluate(image => image.closest('a, button, [role="link"], [tabindex]'))).toBeNull();
  const [web, googlePlay] = linkBounds;
  const appStore = await appStoreBadge.boundingBox();
  const overlay = await comingSoon.boundingBox();
  expect(overlay.y).toBeGreaterThanOrEqual(appStore.y);
  expect(overlay.y + overlay.height).toBeLessThanOrEqual(appStore.y + appStore.height);
  expect(overlay.x).toBeGreaterThanOrEqual(appStore.x);
  expect(overlay.x + overlay.width).toBeLessThanOrEqual(appStore.x + appStore.width);
  expect(appStore.y).toBeGreaterThanOrEqual(web.y + web.height);
  expect(googlePlay.y + googlePlay.height / 2).toBe(appStore.y + appStore.height / 2);
  expect(googlePlay.x).toBeGreaterThan(appStore.x);
  for (const badge of await appLinks.getByRole('img').all()) {
    await expect.poll(() => badge.evaluate(image => image.naturalWidth)).toBeGreaterThan(0);
  }
}

test('desktop shows the app links and feed screenshot above the fold', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/');

  const heading = page.getByRole('heading', { level: 1 });
  await expect(heading).toHaveText('A new home for makers.');
  await expectAppLinksAboveFold(page);
  const screenshot = page.getByRole('img', { name: 'CraftSky mobile feed showing textile project posts' });
  await expect(screenshot).toHaveJSProperty('naturalWidth', 1080);
  await expect(screenshot).toBeInViewport({ ratio: 1 });
  const textBounds = await page.locator('.hero__text').boundingBox();
  const screenshotBounds = await screenshot.boundingBox();
  expect(screenshotBounds.x).toBeGreaterThan(textBounds.x + textBounds.width);
  expect(screenshotBounds.width).toBe(317);
  await expect(page.getByRole('timer')).toHaveCount(0);
  await expect(page.getByText(/join the waiting list/i)).toHaveCount(0);
  await expect(page.getByText('Ready for a new home for your makes?')).toHaveCount(0);
  await expect(page.getByText('Learn More', { exact: true })).toHaveCount(0);
});

test('the hero adapts to phones, tablets and short windows', async ({ page }) => {
  const layouts = [
    { width: 390, height: 600, screenshotOnRight: false },
    { width: 667, height: 375, screenshotOnRight: false },
    { width: 768, height: 1024, screenshotOnRight: true },
    { width: 844, height: 390, screenshotOnRight: true },
    { width: 1280, height: 600, screenshotOnRight: true },
  ];
  await page.goto('/');
  const hero = page.locator('#hero');
  const text = hero.locator('.hero__text');
  const screenshot = hero.getByRole('img', { name: 'CraftSky mobile feed showing textile project posts' });

  for (const { width, height, screenshotOnRight } of layouts) {
    await test.step(`${width} × ${height}`, async () => {
      await page.setViewportSize({ width, height });
      await expectAppLinksAboveFold(page);
      expect(await hero.evaluate(element => element.scrollWidth - element.clientWidth)).toBe(0);

      const textBounds = await text.boundingBox();
      const screenshotBounds = await screenshot.boundingBox();
      if (screenshotOnRight) {
        expect(screenshotBounds.x).toBeGreaterThan(textBounds.x + textBounds.width);
        expect(screenshotBounds.y).toBeLessThan(textBounds.y + textBounds.height);
        await expect(screenshot).toBeInViewport({ ratio: 1 });
      } else {
        expect(screenshotBounds.y).toBeGreaterThan(textBounds.y + textBounds.height);
      }
    });
  }
});

test('the former waitlist page and signup script are unavailable', async ({ request }) => {
  for (const route of ['/waitlist', '/waitlist.html', '/waitlist.js']) {
    const response = await request.get(route);
    expect(response.status(), route).toBe(404);
  }
});

test.describe('without JavaScript', () => {
  test.use({ javaScriptEnabled: false });

  test('all app links fit a narrow viewport above the screenshot', async ({ page }) => {
    await page.setViewportSize({ width: 320, height: 568 });
    await page.goto('/');

    await expectAppLinksAboveFold(page);
    const screenshot = page.getByRole('img', { name: 'CraftSky mobile feed showing textile project posts' });
    await expect(screenshot).toHaveJSProperty('naturalWidth', 1080);
    const textBounds = await page.locator('.hero__text').boundingBox();
    const screenshotBounds = await screenshot.boundingBox();
    expect(screenshotBounds.y).toBeGreaterThan(textBounds.y + textBounds.height);
    expect(screenshotBounds.width).toBe(173);
  });

  test('the platform and Instagram links work without JavaScript', async ({ page }) => {
    await page.route('https://www.youtube-nocookie.com/**', route => route.abort());
    await page.goto('/');
    const article = page.locator('#how-it-works').getByRole('link', { name: 'Moving from Instagram to CraftSky?' });
    await expect(article).toHaveAttribute('href', 'https://leaflet.pub/p/did:plc:lmmx63zcns6gewgxqfdt4kof/3n35tu6qyxc2i');
    const faq = page.locator('#faq');

    await faq.getByText('Where can I use CraftSky?', { exact: true }).click();
    await expect(faq.getByText('The iOS app is coming soon.', { exact: false })).toBeVisible();
    await expect(faq.getByRole('link', { name: 'iOS', exact: true })).toHaveCount(0);
    await expect(faq.getByRole('link', { name: 'Android', exact: true }))
      .toHaveAttribute('href', 'https://play.google.com/store/apps/details?id=social.craftsky.app');
    const webApp = faq.getByRole('link', { name: 'open CraftSky in your browser' });
    await expect(webApp).toBeVisible();
    await expect(webApp).toHaveAttribute('href', 'https://app.craftsky.social/');

    await faq.getByText('Can I find people I follow on Instagram?', { exact: true }).click();
    await faq.getByRole('link', { name: 'Instagram import guide' }).click();
    await expect(page).toHaveURL(/\/instagram-import$/);
    await expect(page.getByRole('heading', { name: 'How to export your Instagram following' })).toBeVisible();
    await page.getByRole('link', { name: 'See how to import your Instagram posts' }).click();
    await expect(page).toHaveURL(/\/instagram-import-posts$/);
    await expect(page.getByRole('heading', { name: 'How to export and import your Instagram posts' })).toBeVisible();
  });
});

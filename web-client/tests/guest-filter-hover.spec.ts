import { test, expect } from './healthy-status';

for (const colorScheme of ['light', 'dark'] as const) {
	for (const reducedMotion of ['no-preference', 'reduce'] as const) {
		test(`project search supports keyboard activation in ${colorScheme} with ${reducedMotion} motion`, async ({
			page
		}) => {
			await page.setViewportSize({ width: 800, height: 900 });
			await page.emulateMedia({ colorScheme, reducedMotion });
			await page.goto('/feed?craft=sewing');
			await page.getByRole('button', { name: 'Explore CraftSky' }).click();
			const button = page.getByRole('link', {
				name: 'Search projects',
				exact: true
			});
			await expect(button).toBeVisible();
			await button.hover();
			await button.focus();
			await page.keyboard.press('Enter');
			await expect(
				page.getByRole('heading', { name: 'Advanced search' })
			).toBeVisible();
			await expect(
				page.getByRole('searchbox', { name: 'Project type', exact: true })
			).toBeVisible();
		});
	}
}

import { expect, type Page } from '@playwright/test';

// The runner resets policy completion only. The account can already have a
// synced or independent profile from a previous run.
export async function saveIndependentBio(page: Page, bio: string) {
	const importProfile = page.getByRole('button', {
		name: 'Import from Bluesky'
	});
	const synced = page.getByRole('switch', {
		name: 'Keep in sync with Bluesky',
		checked: true
	});
	const field = page.getByRole('textbox', { name: /^Bio/ });
	await expect(importProfile.or(synced).or(field)).toBeVisible();
	if (await importProfile.isVisible()) {
		await importProfile.click();
		await expect(synced).toBeVisible();
	}
	if (await synced.isVisible()) await synced.click();
	await field.fill(bio);
	await page.getByRole('button', { name: 'Save & next', exact: true }).click();
	await expect(page.getByRole('progressbar')).toHaveAttribute(
		'aria-valuenow',
		'2'
	);
}

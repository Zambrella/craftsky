import { test as base } from '@playwright/test';

export { expect, type Page } from '@playwright/test';

// Keep live announcements and maintenance controls out of unrelated flows.
export const test = base.extend({
	page: async ({ page }, use) => {
		await page.route('**/api/service-status', (route) =>
			route.fulfill({ json: { schemaVersion: 2, revision: 'fixture-healthy' } })
		);
		await use(page);
	}
});

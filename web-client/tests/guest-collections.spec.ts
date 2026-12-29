import { test, expect } from '@playwright/test';
const path = '/profiles/did%3Aplc%3Aalice/collections/3kabcde234567';
test('guest collection HTML, link preview and visible project', async ({
	request,
	page
}) => {
	const response = await request.get(path);
	expect(response.status()).toBe(200);
	const html = await response.text();
	expect(html).toContain('Winter knits');
	expect(html).toContain(
		'property="og:image" content="https://cdn.bsky.app/knit.jpg"'
	);
	await page.route('https://cdn.bsky.app/**', (r) => r.abort());
	const profile = await page.goto('/profiles/alice.test');
	expect(await profile!.text()).toContain('Winter knits');
	await page.getByRole('link', { name: /Winter knits/ }).click();
	await expect(
		page.getByRole('heading', { name: 'Winter knits' })
	).toBeVisible();
	await expect(page.getByRole('button', { name: 'Copy link' })).toBeHidden();
	const bar = page
		.locator('header')
		.filter({ has: page.getByLabel('More collection actions') });
	await expect(bar.getByText('Collection', { exact: true })).toBeVisible();
	await expect(bar.getByRole('link', { name: 'Back' })).toHaveAttribute(
		'href',
		'/profiles/did%3Aplc%3Aalice'
	);
	await page.getByLabel('More collection actions').click();
	await expect(
		page.getByRole('link', { name: 'View maker profile' })
	).toHaveAttribute('href', '/profiles/did%3Aplc%3Aalice');
	await expect(
		page.getByRole('button', { name: 'Report collection' })
	).toBeVisible();
	await expect(
		page.getByRole('button', { name: 'Share', exact: true })
	).toBeVisible();
	await expect(
		page.getByRole('button', { name: 'Edit collection' })
	).toHaveCount(0);
	await expect(page.getByRole('button', { name: 'Copy link' })).toBeVisible();
	await page.keyboard.press('Escape');
	await expect(page.getByRole('img', { name: 'Blue jumper' })).toBeVisible();
	await page.getByRole('img', { name: 'Blue jumper' }).click();
	await expect(page).toHaveURL(/\/posts\/did(%3A|:)plc(%3A|:)alice\/first/i);
});

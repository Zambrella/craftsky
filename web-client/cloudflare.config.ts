import { defineConfig } from '@cloudflare/config/public';
import target from './wrangler.preview.json' with { type: 'json' };

// Use the same target and runtime bindings as the preview-only Wrangler uploader.
// SvelteKit supplies the entrypoint and writes the assets during the build.
export default defineConfig({
	accountId: target.account_id,
	worker: {
		name: target.name,
		compatibilityDate: target.compatibility_date,
		compatibilityFlags: target.compatibility_flags,
		workersDev: target.workers_dev,
		previewUrls: target.preview_urls,
		env: {
			[target.assets.binding]: { type: 'assets' },
			...Object.fromEntries(
				Object.entries(target.vars).map(([name, value]) => [
					name,
					{ type: 'text' as const, value }
				])
			)
		}
	}
});

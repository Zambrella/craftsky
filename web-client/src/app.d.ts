/// <reference types="vite/client" />
declare global {
	const __CRAFTSKY_WEB_RELEASE__: string;
	namespace App {
		interface PageState {
			navigationIndex?: number;
			simpleSearchDraft?: string;
			challengeDetails?: string;
			challengeEntry?: { slug: string; owner: string };
			advancedFilters?: boolean;
			projectDetail?: string;
			photoDetails?: string;
			collectionCard?: string;
			videoDetails?: string;
		}
	}
}
export {};

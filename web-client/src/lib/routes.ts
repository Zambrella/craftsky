/** Browser paths shared with the mobile router; composer/editor paths are web pages for mobile modals. */
export function authenticatedRoute(pathname: string): boolean {
	return (
		/^\/profiles\/did(?::|%3[Aa])[^/]+\/collections\/[234567a-z]{13}\/?$/.test(
			pathname
		) ||
		/^(?:\/feed(?:\/manage)?|\/projects|\/search(?:\/(?:tags|advanced))?|\/notifications(?:\/settings)?|\/messages(?:\/(?:new|requests)|\/conversations\/[^/]+(?:\/details|\/report(?:\/[^/]+)?)?)?|\/profile(?:\/edit)?|\/profiles\/[^/]+(?:\/(?:mutual-followers|followers|following))?|\/posts\/[^/]+\/[^/]+(?:\/(?:likes|reposts|quotes))?|\/events\/[^/]+\/[^/]+|\/saved(?:\/folder)?|\/scheduled|\/drafts|\/settings(?:\/[^/]+)*|\/compose(?:\/[^/]+)*)$/.test(
			pathname.replace(/\/$/, '')
		)
	);
}

/** Public reading destinations; all other app routes retain authentication. */
export function guestRoute(pathname: string): boolean {
	return (
		/^\/profiles\/did(?::|%3[Aa])[^/]+\/collections\/[234567a-z]{13}\/?$/.test(
			pathname
		) ||
		/^(?:\/feed|\/projects|\/search(?:\/(?:tags|advanced))?|\/profiles\/(?!me(?:\/|$)|recent(?:\/|$))[^/]+|\/posts\/[^/]+\/[^/]+(?:\/(?:likes|reposts|quotes))?|\/events\/[^/]+\/[^/]+)$/.test(
			pathname.replace(/\/$/, '')
		)
	);
}

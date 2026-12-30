// Bind a return fragment to the tab that requested entry. The public URL
// never authorizes an action. Opening the editor still requires sign-in.
const key = 'craftsky.challenge.entry';
export function signInDestination(
	storage: Storage,
	path: string,
	slug?: string
) {
	storage.removeItem(key);
	if (!slug || path !== '/feed?challenge=' + slug) return path;
	const hash = '#enter=' + crypto.randomUUID();
	storage.setItem(key, slug + hash);
	return path + hash;
}
export function consumeEntry(storage: Storage, slug: string, hash: string) {
	const pending = storage.getItem(key);
	storage.removeItem(key);
	return hash.startsWith('#enter=') && pending === slug + hash;
}

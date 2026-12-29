export interface CollectionPublicationTarget {
	rkey: string;
	make: string;
	state: string;
}
export interface Identity {
	did: string;
	rkey: string;
}
export interface Photo {
	source: string;
	image: string;
}
export interface Entry {
	make: string;
	photo?: Photo;
}
export interface RecordData {
	name: string;
	description?: string;
	position: number;
	items: Entry[];
	cover?: { make: string; photo: Photo; x: number; y: number };
}
export interface Media {
	source: string;
	video?: boolean;
	image: {
		cid: string;
		thumb: string;
		fullsize: string;
		alt: string;
		aspectRatio?: { width: number; height: number };
	};
}
export interface Tile {
	makeUri: string;
	postUri?: string;
	title?: string;
	media?: Media;
	choices?: Media[];
}
export interface Collection extends Identity {
	cursor?: string;
	contains?: boolean;
	name: string;
	description?: string;
	count: number;
	cover?: Media;
	x: number;
	y: number;
	items?: Tile[];
	record?: RecordData;
	cid?: string;
}
export const collectionPath = ({ did, rkey }: Identity) =>
	'/profiles/' +
	encodeURIComponent(did) +
	'/collections/' +
	encodeURIComponent(rkey);
export const link = (id: Identity) =>
	'https://app.craftsky.social' + collectionPath(id);
export const key = (uri: string) => uri.split('/').at(-1)!;
export function move<T>(items: T[], from: number, to: number) {
	const result = items.slice();
	result.splice(to, 0, ...result.splice(from, 1));
	return result;
}
export function exactPhoto(choices: Media[], photo?: Photo) {
	return (
		photo &&
		choices.find(
			(m) =>
				!m.video &&
				m.image.cid === photo.image &&
				key(m.source) === photo.source
		)
	);
}
export function chosen(choices: Media[], photo?: Photo) {
	return (
		exactPhoto(choices, photo) ?? choices.find((m) => !m.video) ?? choices[0]
	);
}

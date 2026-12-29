import {
	loadCardImage,
	shareCardAvatarURL
} from '../social/profile-share-card';
import type { Collection, Tile } from './model';
import { collectionImageName, footerHeight, layout } from './card';
import type { Profile } from '../../api/client';
export async function renderCard(
	view: Collection,
	profile: Profile,
	selected: Tile[],
	height: number
) {
	const canvas = document.createElement('canvas');
	canvas.width = 1080;
	canvas.height = height;
	const ctx = canvas.getContext('2d')!;

	const avatarURL = shareCardAvatarURL(profile.avatar);
	const maker = profile.displayName || profile.handle;
	const [photos, avatar] = await Promise.all([
		Promise.all(
			selected.map((tile) => {
				const url = tile.media!.image.fullsize;
				return loadCardImage(
					new URL(url).origin === 'https://cdn.bsky.app'
						? '/api/project-share-photo?url=' + encodeURIComponent(url)
						: url
				);
			})
		),

		avatarURL ? loadCardImage(avatarURL).catch(() => null) : null,
		document.fonts.load(
			'88px "DM Serif Display"',
			view.name + 'CraftSky' + maker
		),
		document.fonts.load('32px Outfit', profile.handle)
	]);
	function fill(
		img: HTMLImageElement,
		x: number,
		y: number,
		w: number,
		h: number,
		anchor = 0.5
	) {
		const scale = Math.max(w / img.width, h / img.height);
		ctx.drawImage(
			img,
			(img.width - w / scale) / 2,
			(img.height - h / scale) * anchor,
			w / scale,
			h / scale,
			x,
			y,
			w,
			h
		);
	}

	ctx.fillStyle = '#f8f1e5';
	ctx.fillRect(0, 0, 1080, height);
	const cells = layout(photos.length, 1080, height);
	const hero = cells[0].h;
	cells.forEach(({ x, y, w, h }, i) => {
		fill(photos[i], x, y, w, h, i ? 0.5 : 0.24);
	});
	const fade = ctx.createLinearGradient(0, hero - 330, 0, hero);
	fade.addColorStop(0, 'rgba(17,19,33,0)');
	fade.addColorStop(1, 'rgba(17,19,33,.85)');
	ctx.fillStyle = fade;
	ctx.fillRect(0, hero - 330, 1080, 330);
	ctx.fillStyle = 'white';
	const serif = '"DM Serif Display",serif';
	ctx.font = '88px ' + serif;
	const title = Array.from(view.name);
	let lines = [view.name];
	if (ctx.measureText(view.name).width > 992) {
		let mid = Math.floor(title.length / 2);
		const breaks = title
			.map((c, i) => (c === ' ' ? i : 0))
			.filter((i) => i > mid * 0.6 && i < mid * 1.4);
		if (breaks.length)
			mid = breaks.sort((a, b) => Math.abs(a - mid) - Math.abs(b - mid))[0];
		lines = [
			title.slice(0, mid).join('').trim(),
			title.slice(mid).join('').trim()
		];
	}
	const size = Math.min(
		88,
		...lines.map((line) => (88 * 992) / ctx.measureText(line).width)
	);
	ctx.font = size + 'px ' + serif;
	lines.forEach((line, i) =>
		ctx.fillText(
			line,
			44,
			hero - 35 - (lines.length - 1 - i) * size * 1.04,
			992
		)
	);
	const center = height - footerHeight / 2;
	if (avatar) {
		ctx.save();
		ctx.beginPath();
		ctx.arc(97, center, 55, 0, Math.PI * 2);
		ctx.clip();
		fill(avatar, 42, center - 55, 110, 110);
		ctx.restore();
	}
	ctx.fillStyle = '#443e38';
	ctx.font = '57px ' + serif;
	const logoX = canvas.width - 42 - ctx.measureText('CraftSky').width;
	ctx.fillText('CraftSky', logoX, center + 19);
	ctx.fillStyle = '#b9ad99';
	ctx.fillRect(logoX - 42, center - 45, 3, 90);
	const x = avatar ? 182 : 42;
	const textWidth = logoX - 84 - x;
	ctx.fillStyle = '#221b1a';
	ctx.font = '54px ' + serif;
	ctx.fillText(maker, x, center - 4, textWidth);
	ctx.font = '33px Outfit,sans-serif';
	ctx.fillText('@' + profile.handle, x, center + 45, textWidth);
	const blob = await new Promise<Blob>((resolve, reject) =>
		canvas.toBlob((v) => (v ? resolve(v) : reject(Error())), 'image/png')
	);
	return new File([blob], collectionImageName(view.name), {
		type: 'image/png'
	});
}

import type { Post } from '#lib/api/client.ts';
import { label, safeURL } from '#lib/public.ts';
import { craftIconPath } from './craft-icons';
import { loadCardImage } from './profile-share-card';

export function projectCover(
	post: Pick<Post, 'project' | 'images'> & { author: { handle: string } },
	index: number
) {
	const common = post.project?.common;
	const source = safeURL(post.images?.[index]?.fullsize);
	if (!common || !source) return;
	const pattern = (common.patterns ?? [common.pattern]).find((p) =>
		p?.name?.trim()
	);
	const designer = pattern?.designer?.trim();
	const status = common.status?.split('#').at(-1);
	const craft = label(common.craftType);
	return {
		source,
		iconPath: craftIconPath(common.craftType),
		title: common.title?.trim() || craft,
		maker: 'by @' + post.author.handle,
		pattern: pattern
			? 'Pattern · ' +
				pattern.name!.trim() +
				(designer ? ' by ' + designer : '')
			: '',
		badge:
			status === 'finished' && craft === 'Knitting'
				? 'Finished knit'
				: status
					? label(status)
					: craft
	};
}
export type ProjectCover = NonNullable<ReturnType<typeof projectCover>>;

export async function renderProjectCard(card: ProjectCover) {
	const serif = '"DM Serif Display"';
	const [photo, icon] = await Promise.all([
		loadCardImage(
			new URL(card.source).origin === 'https://cdn.bsky.app'
				? '/api/project-share-photo?url=' + encodeURIComponent(card.source)
				: card.source
		),
		card.iconPath
			? loadCardImage(card.iconPath).catch(() => undefined)
			: undefined,
		document.fonts.load('140px ' + serif),
		document.fonts.load('italic 140px ' + serif),
		document.fonts.load('38px Outfit'),
		document.fonts.load('600 30px Outfit')
	]);
	const canvas = document.createElement('canvas');
	canvas.width = 1080;
	canvas.height = 1350;
	const ctx = canvas.getContext('2d')!;
	const scale = Math.max(1080 / photo.naturalWidth, 1350 / photo.naturalHeight);
	const w = photo.naturalWidth * scale,
		h = photo.naturalHeight * scale;
	// Match the preview even when the source image has transparent pixels.
	ctx.fillStyle = '#1535d6';
	ctx.fillRect(0, 0, canvas.width, canvas.height);
	ctx.drawImage(photo, (1080 - w) / 2, (1350 - h) / 2, w, h);
	const shade = ctx.createLinearGradient(0, 0, 0, 1350);
	shade.addColorStop(0, '#240a0355');
	shade.addColorStop(0.36, '#240a0300');
	shade.addColorStop(1, '#240a03c9');
	ctx.fillStyle = shade;
	ctx.fillRect(0, 0, 1080, 1350);
	const cream = '#fff8e6';
	ctx.fillStyle = cream;
	ctx.textBaseline = 'middle';
	ctx.font = '54px ' + serif;
	ctx.fillText('CraftSky', 54, 85);
	ctx.font = '600 30px Outfit';
	const iconSpace = icon ? 47 : 0;
	const width =
		Math.min(670 - iconSpace, ctx.measureText(card.badge).width) +
		54 +
		iconSpace;
	ctx.beginPath();
	ctx.roundRect(1026 - width, 56, width, 58, 29);
	ctx.fill();
	ctx.fillStyle = '#651906';
	const left = 1053 - width;
	if (icon) {
		const glyph = document.createElement('canvas');
		glyph.width = glyph.height = 36;
		const mask = glyph.getContext('2d')!;
		mask.drawImage(icon, 0, 0, 36, 36);
		mask.globalCompositeOperation = 'source-in';
		mask.fillStyle = ctx.fillStyle;
		mask.fillRect(0, 0, 36, 36);
		ctx.drawImage(glyph, left, 67);
	}
	ctx.fillText(card.badge, left + iconSpace, 85, width - 54 - iconSpace);
	ctx.fillStyle = cream;
	if (card.pattern) {
		ctx.font = '32px Outfit';
		ctx.fillText(card.pattern, 60, 1272, 960);
	}
	const makerY = card.pattern ? 1220 : 1270;
	ctx.font = '38px Outfit';
	ctx.fillText(card.maker, 60, makerY, 960);
	const words = card.title.split(/\s+/);
	// Balance the two lines, leaving the second in italic.
	let split = 1;
	for (let i = 2; i < words.length; i++) {
		if (
			Math.abs(words.slice(0, i).join(' ').length - card.title.length / 2) <
			Math.abs(words.slice(0, split).join(' ').length - card.title.length / 2)
		)
			split = i;
	}
	const lines =
		words.length === 1
			? [card.title]
			: [words.slice(0, split).join(' '), words.slice(split).join(' ')];
	// Scale both title lines together so wider words keep their proportions.
	const font = (i: number, size: number) =>
		(i ? 'italic ' : '') + size + 'px ' + serif;
	const widths = lines.map((line, i) => {
		ctx.font = font(i, 140);
		return ctx.measureText(line).width;
	});
	const size = Math.min(140, (140 * 960) / Math.max(...widths));
	for (const [i, line] of lines.entries()) {
		ctx.font = font(i, size);
		ctx.fillText(
			line,
			60,
			makerY - 52 - size * (0.45 + (lines.length - 1 - i) * 0.89)
		);
	}
	const blob = await new Promise<Blob>((resolve, reject) =>
		canvas.toBlob(
			(b) =>
				b ? resolve(b) : reject(new Error('Share card PNG encoding failed')),
			'image/png'
		)
	);
	return new File([blob], 'CraftSky-project.png', { type: 'image/png' });
}

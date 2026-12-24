import { describe, expect, it } from 'vitest';
import { projectCover } from './project-share-card';
const post = {
	author: { handle: 'nell.knits' },
	images: [
		{ alt: 'First', fullsize: 'https://example.com/1' },
		{ alt: 'Second', fullsize: 'https://example.com/2' }
	],
	project: {
		common: {
			craftType: 'social.craftsky.feed.defs#knitting',
			status: 'social.craftsky.feed.defs#wip',
			title: 'Seaside Cardigan'
		}
	}
};
describe('project photo covers', () => {
	it('uses the selected photo without assuming a pattern or completed project', () => {
		expect(projectCover(post, 1)).toEqual({
			source: 'https://example.com/2',
			iconPath: '/craft_icons/knitting.svg',
			title: 'Seaside Cardigan',
			maker: 'by @nell.knits',
			pattern: '',
			badge: 'Work in progress'
		});
	});
	it('uses the first named pattern and falls back to the craft for untitled projects', () => {
		const common = {
			...post.project.common,
			title: ' ',
			patterns: [{ name: ' ' }, { name: 'Seaside' }]
		};
		expect(projectCover({ ...post, project: { common } }, 0)).toMatchObject({
			title: 'Knitting',
			pattern: 'Pattern · Seaside'
		});
	});
	it('excludes non-projects and missing or unsafe photos', () => {
		expect(projectCover({ ...post, project: undefined }, 0)).toBeUndefined();
		expect(projectCover(post, 2)).toBeUndefined();
		expect(
			projectCover(
				{ ...post, images: [{ alt: '', fullsize: 'javascript:void(0)' }] },
				0
			)
		).toBeUndefined();
	});
});

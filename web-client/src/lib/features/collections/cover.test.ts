import { expect, it } from 'vitest';
import { coverOffset } from './cover';
it('centers a focal point and clamps each cropped axis', () => {
	expect(coverOffset(400, 100, 0)).toBe(0);
	expect(coverOffset(400, 100, 6250)).toBe(200);
	expect(coverOffset(400, 100, 10000)).toBe(300);
	expect(coverOffset(100, 100, 10000)).toBe(0);
});

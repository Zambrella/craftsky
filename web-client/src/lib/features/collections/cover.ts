/** Source-space origin for one axis of a fill crop, in image pixels. */
export function coverOffset(source: number, visible: number, focus: number) {
	return Math.max(
		0,
		Math.min(source - visible, (source * focus) / 10000 - visible / 2)
	);
}

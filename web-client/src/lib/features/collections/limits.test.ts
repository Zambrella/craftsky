import { expect, it } from 'vitest';
import { limitText } from '../composer/text-limit';
import { collectionLimits } from './limits';

it('bounds collection text without splitting a pasted grapheme', () => {
	const name = 'é'.repeat(50);
	expect(limitText(name + 'a', collectionLimits.name)).toBe(name);
	const description = '🪡'.repeat(500);
	expect(limitText(description + 'a', collectionLimits.description)).toBe(
		description
	);
	expect(limitText('a' + '\u0301'.repeat(250), collectionLimits.name)).toBe('');
});

import { describe, expect, it } from 'vitest';
import { buyOptions, formatCoins } from './coins.js';

describe('buyOptions', () => {
	it('propose x1, la moitié et le maximum plafonné à 5', () => {
		expect(buyOptions(650, 100)).toEqual([1, 3, 5]);
		expect(buyOptions(400, 100)).toEqual([1, 2, 4]);
		expect(buyOptions(10_000, 100)).toEqual([1, 3, 5]);
	});

	it('ne propose pas deux fois le même nombre', () => {
		expect(buyOptions(200, 100)).toEqual([1, 2]);
		expect(buyOptions(150, 100)).toEqual([1]);
	});

	it('ne propose rien sans assez de solde', () => {
		expect(buyOptions(50, 100)).toEqual([]);
		expect(buyOptions(500, 0)).toEqual([]);
	});
});

describe('formatCoins', () => {
	it('sépare les milliers à la française', () => {
		expect(formatCoins(1250).replace(/\s/g, ' ')).toBe('1 250 HC');
		expect(formatCoins(null)).toBe('0 HC');
	});
});

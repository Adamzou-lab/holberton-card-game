import { describe, expect, it } from 'vitest';
import { fxFor, tierOf } from './rarity-fx.js';

describe('tierOf', () => {
	it('donne toujours le niveau maximal à la rareté la plus haute', () => {
		for (let count = 2; count <= 9; count++) expect(tierOf(count - 1, count)).toBe(5);
	});
	it('donne le niveau 4 à la deuxième rareté la plus haute', () => {
		for (let count = 3; count <= 9; count++) expect(tierOf(count - 2, count)).toBe(4);
	});
	it('répartit 4 raretés comme commune, rare, légendaire, mythique', () => {
		expect([0, 1, 2, 3].map((r) => tierOf(r, 4))).toEqual([0, 2, 4, 5]);
	});
	it('reste croissant avec beaucoup de raretés', () => {
		const tiers = Array.from({ length: 8 }, (_, r) => tierOf(r, 8));
		for (let i = 1; i < tiers.length; i++) expect(tiers[i]).toBeGreaterThanOrEqual(tiers[i - 1]);
		expect(tiers[0]).toBe(0);
	});
	it('ne plante pas sur des cas limites', () => {
		expect(tierOf(0, 0)).toBe(0);
		expect(tierOf(-1, 4)).toBe(0);
		expect(tierOf(0, 1)).toBe(0);
	});
});

describe('fxFor', () => {
	it('ajoute les effets niveau par niveau', () => {
		expect(fxFor(0)).toMatchObject({ tease: false, burst: 0, shake: 0 });
		expect(fxFor(2)).toMatchObject({ tease: true, tremble: false });
		expect(fxFor(3)).toMatchObject({ tremble: true, stars: true, suspense: false });
		expect(fxFor(4)).toMatchObject({
			suspense: true,
			rays: true,
			rainbow: false,
			shake: 1,
			flipMs: 1200
		});
		expect(fxFor(5)).toMatchObject({ rainbow: true, shake: 2, suspenseMs: 1100, burst: 200 });
	});
});

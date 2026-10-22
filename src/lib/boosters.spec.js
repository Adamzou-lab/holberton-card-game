import { describe, expect, it } from 'vitest';
import { boosterOdds } from './boosters.js';

const rarities = [
	{ id: 'commune', name: 'Commune', color: '#aaa', drop_weight: 60 },
	{ id: 'rare', name: 'Rare', color: '#00f', drop_weight: 30 },
	{ id: 'mythique', name: 'Mythique', color: '#f00', drop_weight: 10 }
];

describe('boosterOdds', () => {
	it('ne compte que les raretés présentes dans le booster', () => {
		const odds = boosterOdds(rarities, ['commune', 'rare']);
		expect(odds.map((o) => [o.id, o.pct])).toEqual([
			['commune', '67'],
			['rare', '33']
		]);
	});

	it('garde une décimale sous 10 %', () => {
		expect(boosterOdds(rarities, ['commune', 'rare', 'mythique']).at(-1)?.pct).toBe('10');
		expect(
			boosterOdds(
				[...rarities, { id: 'x', name: 'X', color: '#000', drop_weight: 0.5 }],
				['commune', 'x']
			).at(-1)?.pct
		).toBe('0,8');
	});

	it('ne dit rien d’un booster secret', () => {
		expect(boosterOdds(rarities, null)).toEqual([]);
	});

	it('applique un événement de taux en cours', () => {
		const odds = boosterOdds(rarities, ['commune', 'rare', 'mythique'], (id) =>
			id === 'mythique' ? 5 : 1
		);
		const mythique = odds.find((o) => o.id === 'mythique');
		expect(mythique?.pct).toBe('36');
		expect(mythique?.boosted).toBe(true);
		expect(odds.find((o) => o.id === 'rare')?.boosted).toBe(false);
	});
});

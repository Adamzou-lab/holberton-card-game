import { describe, expect, it } from 'vitest';
import { countByCard, formatCountdown, initials, sortForReveal } from './format.js';

describe('formatCountdown', () => {
	it('affiche « maintenant » quand le délai est écoulé', () => {
		expect(formatCountdown(0)).toBe('maintenant');
		expect(formatCountdown(-5000)).toBe('maintenant');
	});
	it('affiche les heures et minutes, minutes et secondes, ou secondes', () => {
		expect(formatCountdown(3_725_000)).toBe('1 h 02 min');
		expect(formatCountdown(125_000)).toBe('2 min 05 s');
		expect(formatCountdown(9_200)).toBe('10 s');
	});
});

describe('initials', () => {
	it('prend la première lettre des deux premiers mots', () => {
		expect(initials('ada lovelace byron')).toBe('AL');
		expect(initials('Élodie')).toBe('É');
		expect(initials('')).toBe('');
	});
});

describe('sortForReveal', () => {
	const rarities = [{ id: 'commune' }, { id: 'rare' }, { id: 'legendaire' }];
	it('range de la rareté la plus basse à la plus haute en gardant l’ordre de tirage', () => {
		const cards = [
			{ name: 'a', rarity_id: 'legendaire' },
			{ name: 'b', rarity_id: 'commune' },
			{ name: 'c', rarity_id: 'rare' },
			{ name: 'd', rarity_id: 'commune' }
		];
		expect(sortForReveal(cards, rarities).map((c) => c.name)).toEqual(['b', 'd', 'c', 'a']);
	});
});

describe('countByCard', () => {
	it('compte les exemplaires par carte', () => {
		const counts = countByCard([{ card_id: 'x' }, { card_id: 'y' }, { card_id: 'x' }]);
		expect(counts.get('x')).toBe(2);
		expect(counts.get('y')).toBe(1);
		expect(counts.get('z')).toBeUndefined();
	});
});

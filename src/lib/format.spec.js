import { describe, expect, it } from 'vitest';
import {
	countByCard,
	deName,
	formatCountdown,
	initials,
	parseDate,
	sortForReveal,
	timeAgo
} from './format.js';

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

describe('timeAgo', () => {
	const now = Date.parse('2026-10-17T12:00:00Z');
	it('affiche une durée relative courte', () => {
		expect(timeAgo('2026-10-17T11:59:30Z', now)).toBe("à l'instant");
		expect(timeAgo('2026-10-17T11:55:00Z', now)).toBe('il y a 5 min');
		expect(timeAgo('2026-10-17T09:00:00Z', now)).toBe('il y a 3 h');
		expect(timeAgo('2026-10-15T12:00:00Z', now)).toBe('il y a 2 j');
	});
});

describe('deName', () => {
	it('élide devant une voyelle', () => {
		expect(deName('Adam')).toBe("d'Adam");
		expect(deName('Erwan')).toBe("d'Erwan");
		expect(deName('Noham')).toBe('de Noham');
	});
});

describe('parseDate', () => {
	it('lit les dates de la base avec 6 décimales', () => {
		expect(parseDate('2026-10-20T10:00:00.123456+00:00').getTime()).toBe(
			Date.UTC(2026, 9, 20, 10, 0, 0, 123)
		);
		expect(parseDate('2026-10-20 10:00:00+00').getTime()).toBe(Date.UTC(2026, 9, 20, 10));
	});
});

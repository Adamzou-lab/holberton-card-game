import { describe, expect, it } from 'vitest';
import {
	clampOffset,
	cropRect,
	dropChances,
	intervalToHours,
	nameFromFilename,
	slugify
} from './admin.js';

describe('nameFromFilename', () => {
	it('transforme un nom de fichier en nom de carte', () => {
		expect(nameFromFilename('marie-dupont.jpg')).toBe('Marie Dupont');
		expect(nameFromFilename('JEAN_PIERRE_martin_2.png')).toBe('Jean Pierre Martin');
		expect(nameFromFilename('élodie.Morel.HEIC')).toBe('Élodie Morel');
	});
});

describe('slugify', () => {
	it('crée un identifiant sans accents ni espaces', () => {
		expect(slugify('Ultra Légendaire')).toBe('ultra-legendaire');
		expect(slugify('  Épique !! ')).toBe('epique');
	});
});

describe('dropChances', () => {
	const rarities = [
		{ id: 'commune', drop_weight: 60 },
		{ id: 'rare', drop_weight: 30 },
		{ id: 'legendaire', drop_weight: 10 }
	];
	it('répartit les chances entre les raretés qui ont des cartes actives', () => {
		const chances = dropChances(
			rarities,
			new Map([
				['commune', 4],
				['rare', 2],
				['legendaire', 1]
			])
		);
		expect(chances.get('commune')).toBeCloseTo(60);
		expect(chances.get('legendaire')).toBeCloseTo(10);
	});
	it('exclut les raretés sans carte active, comme le serveur', () => {
		const chances = dropChances(
			rarities,
			new Map([
				['commune', 4],
				['rare', 2]
			])
		);
		expect(chances.get('legendaire')).toBeNull();
		expect(chances.get('commune')).toBeCloseTo((60 / 90) * 100);
	});
});

describe('intervalToHours', () => {
	it('lit les durées renvoyées par Postgres', () => {
		expect(intervalToHours('05:00:00')).toBe(5);
		expect(intervalToHours('00:30:00')).toBe(0.5);
		expect(intervalToHours('1 day 02:00:00')).toBe(26);
		expect(intervalToHours('3 days')).toBe(72);
		expect(intervalToHours(null)).toBe(0);
	});
});

describe('recadrage', () => {
	const base = { imgW: 1000, imgH: 1000, frameW: 63, frameH: 88 };
	it('centre la photo et garde le format carte sans zoom', () => {
		const r = cropRect({ ...base, zoom: 1, x: 0, y: 0 });
		expect(r.sh).toBeCloseTo(1000);
		expect(r.sw / r.sh).toBeCloseTo(63 / 88);
		expect(r.sx).toBeCloseTo((1000 - r.sw) / 2);
	});
	it('ne laisse jamais de bord vide', () => {
		const off = clampOffset({ ...base, zoom: 1, x: 500, y: 500 });
		expect(off.y).toBe(0);
		const r = cropRect({ ...base, zoom: 1, ...off });
		expect(r.sx + r.sw).toBeLessThanOrEqual(1000);
		expect(r.sx).toBeGreaterThanOrEqual(0);
	});
	it('zoomer réduit la zone copiée', () => {
		const r = cropRect({ ...base, zoom: 2, x: 0, y: 0 });
		expect(r.sh).toBeCloseTo(500);
	});
});

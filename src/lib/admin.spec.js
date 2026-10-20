import { describe, expect, it } from 'vitest';
import {
	clampOffset,
	cropRect,
	dropChances,
	intervalToHours,
	isGenericPhotoName,
	nameFromFilename,
	slugify
} from './admin.js';

describe('nameFromFilename', () => {
	it('transforme un nom de fichier en nom de carte', () => {
		expect(nameFromFilename('marie-dupont.jpg')).toBe('Marie Dupont');
		expect(nameFromFilename('JEAN_PIERRE_martin_2.png')).toBe('Jean Pierre Martin');
		expect(nameFromFilename('élodie.Morel.HEIC')).toBe('Élodie Morel');
	});
	it('retire un numéro collé au nom', () => {
		expect(nameFromFilename('adam2.jpg')).toBe('Adam');
		expect(nameFromFilename('marie-dupont12.png')).toBe('Marie Dupont');
	});
	it('retire un numéro entre parenthèses', () => {
		expect(nameFromFilename('adam (1).jpg')).toBe('Adam');
		expect(nameFromFilename('marie.dupont(2).jpeg')).toBe('Marie Dupont');
	});
	it("reconnaît un nom d'appareil photo même suivi de sa date", () => {
		expect(isGenericPhotoName(nameFromFilename('IMG_20240101_120000.jpg'))).toBe(true);
	});
});

describe('isGenericPhotoName', () => {
	it("repère les noms d'appareil photo sans prénom", () => {
		for (const name of [
			'',
			'  ',
			'IMG',
			'image',
			'DSC',
			'DSCN',
			'pxl',
			'Photo',
			'picture',
			'Screenshot',
			'capture',
			"Capture d'écran",
			'Capture d’écran',
			'WhatsApp Image',
			'Snapchat',
			'2024'
		]) {
			expect(isGenericPhotoName(name), name).toBe(true);
		}
	});
	it('laisse passer les prénoms', () => {
		expect(isGenericPhotoName('Adam')).toBe(false);
		expect(isGenericPhotoName('Imane')).toBe(false);
		expect(isGenericPhotoName('Marie Dupont')).toBe(false);
	});
	it('reconnaît les noms datés des applications', () => {
		expect(isGenericPhotoName(nameFromFilename('WhatsApp Image 2024-01-01 at 10.00.00.jpeg'))).toBe(
			true
		);
		expect(isGenericPhotoName(nameFromFilename('IMG_20240101_123456.jpg'))).toBe(true);
		expect(isGenericPhotoName('Adam')).toBe(false);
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

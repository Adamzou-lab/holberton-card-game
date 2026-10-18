import { describe, expect, it } from 'vitest';
import {
	findCharacterByName,
	firstFreeRarity,
	groupByCharacter,
	markNewCharacters,
	metFirst
} from './characters.js';

const rarities = [{ id: 'commune' }, { id: 'rare' }, { id: 'epique' }];
const categories = [{ id: 'etudiant' }, { id: 'staff' }];

describe('groupByCharacter', () => {
	const characters = [
		{ id: 's', name: 'Sofian', category_id: 'staff' },
		{ id: 'n', name: 'Noham', category_id: 'etudiant' },
		{ id: 'a', name: 'Adam', category_id: 'etudiant' }
	];
	const cards = [
		{ id: 1, character_id: 'a', rarity_id: 'epique' },
		{ id: 2, character_id: 'a', rarity_id: 'commune' },
		{ id: 3, character_id: 's', rarity_id: 'rare' }
	];

	it('trie par catégorie puis par nom', () => {
		const groups = groupByCharacter(characters, cards, rarities, categories);
		expect(groups.map((g) => g.character.name)).toEqual(['Adam', 'Noham', 'Sofian']);
	});

	it('range les versions de la rareté la plus basse à la plus haute', () => {
		const [adam] = groupByCharacter(characters, cards, rarities, categories);
		expect(adam.versions.map((v) => v.rarity_id)).toEqual(['commune', 'epique']);
	});

	it('range les versions par booster, puis par rareté', () => {
		const versions = [
			{ id: 1, character_id: 'a', rarity_id: 'commune', booster_id: 'rando' },
			{ id: 2, character_id: 'a', rarity_id: 'rare', booster_id: 'holberton' },
			{ id: 3, character_id: 'a', rarity_id: 'commune', booster_id: 'holberton' }
		];
		const [adam] = groupByCharacter(characters, versions, rarities, categories, [
			{ id: 'holberton' },
			{ id: 'rando' }
		]);
		expect(adam.versions.map((v) => v.id)).toEqual([3, 2, 1]);
	});

	it('garde les personnages sans carte, avec une liste vide', () => {
		const groups = groupByCharacter(characters, cards, rarities, categories);
		expect(groups.find((g) => g.character.id === 'n')?.versions).toEqual([]);
	});
});

describe('firstFreeRarity', () => {
	it('donne la plus basse rareté libre', () => {
		expect(firstFreeRarity(rarities, ['commune'])).toBe('rare');
		expect(firstFreeRarity(rarities, [])).toBe('commune');
	});

	it('renvoie null quand toutes les raretés sont prises', () => {
		expect(firstFreeRarity(rarities, ['commune', 'rare', 'epique'])).toBeNull();
	});
});

describe('findCharacterByName', () => {
	it('ignore la casse et les espaces', () => {
		const list = [{ name: 'Adam' }, { name: 'Jonathan' }];
		expect(findCharacterByName(list, '  jonathan ')).toEqual({ name: 'Jonathan' });
		expect(findCharacterByName(list, 'Yo')).toBeUndefined();
	});
});

describe('markNewCharacters', () => {
	it('met la mention sur la première carte révélée du personnage', () => {
		const revealed = markNewCharacters([
			{ id: 'commune', character_id: 'a', is_new_character: false },
			{ id: 'rare', character_id: 'a', is_new_character: true },
			{ id: 'autre', character_id: 'b', is_new_character: false }
		]);
		expect(revealed.map((c) => c.is_new_character)).toEqual([true, false, false]);
	});
});

describe('metFirst', () => {
	it('met les personnages rencontrés devant, les mystères triés sans leur nom', () => {
		const groups = [
			{ character: { id: 'c', name: 'Adam' } },
			{ character: { id: 'b', name: 'Bruno' } },
			{ character: { id: 'z', name: 'Zoe' } },
			{ character: { id: 'a', name: 'Yann' } }
		];
		const ordered = metFirst(groups, new Set(['z']));
		expect(ordered.map((g) => g.character.id)).toEqual(['z', 'a', 'b', 'c']);
	});
});

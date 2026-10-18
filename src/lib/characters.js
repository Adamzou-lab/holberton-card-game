// Regroupement des cartes par personnage, sans effet de bord (testé dans characters.spec.js).

/**
 * Une entrée par personnage, avec ses versions triées de la rareté la plus basse à la plus haute.
 * Les personnages sont triés par catégorie (dans l'ordre donné), puis par nom.
 * @template {{ id: string, name: string, category_id: string }} P
 * @template {{ character_id: string, rarity_id: string }} C
 * @param {P[]} characters
 * @param {C[]} cards
 * @param {{ id: string }[]} rarities triées par sort_order
 * @param {{ id: string }[]} [categories] triées par sort_order
 * @returns {{ character: P, versions: C[] }[]}
 */
export function groupByCharacter(characters, cards, rarities, categories = []) {
	const rank = new Map(rarities.map((r, i) => [r.id, i]));
	const catRank = new Map(categories.map((c, i) => [c.id, i]));
	/** @type {Map<string, C[]>} */
	const byCharacter = new Map();
	for (const card of cards) {
		const list = byCharacter.get(card.character_id) ?? [];
		list.push(card);
		byCharacter.set(card.character_id, list);
	}
	return [...characters]
		.sort(
			(a, b) =>
				(catRank.get(a.category_id) ?? 99) - (catRank.get(b.category_id) ?? 99) ||
				a.name.localeCompare(b.name, 'fr')
		)
		.map((character) => ({
			character,
			versions: (byCharacter.get(character.id) ?? []).sort(
				(a, b) => (rank.get(a.rarity_id) ?? 0) - (rank.get(b.rarity_id) ?? 0)
			)
		}));
}

/**
 * Première rareté (de la plus basse à la plus haute) que le personnage n'a pas encore.
 * @param {{ id: string }[]} rarities triées par sort_order
 * @param {Iterable<string>} taken raretés déjà utilisées par ses versions
 * @returns {string | null}
 */
export function firstFreeRarity(rarities, taken) {
	const used = new Set(taken);
	return rarities.find((r) => !used.has(r.id))?.id ?? null;
}

/**
 * Personnage existant dont le nom correspond, sans tenir compte de la casse ni des espaces autour.
 * @template {{ name: string }} P
 * @param {P[]} characters
 * @param {string} name
 * @returns {P | undefined}
 */
export function findCharacterByName(characters, name) {
	const key = name.trim().toLocaleLowerCase('fr');
	return characters.find((c) => c.name.trim().toLocaleLowerCase('fr') === key);
}

/**
 * Le tirage marque comme « nouveau personnage » la première carte tirée de chacun ; la révélation
 * suit un autre ordre, donc on reporte la mention sur la première carte révélée de ce personnage.
 * @template {{ character_id: string, is_new_character: boolean }} C
 * @param {C[]} cards dans l'ordre de révélation
 * @returns {C[]}
 */
export function markNewCharacters(cards) {
	const fresh = new Set(cards.filter((c) => c.is_new_character).map((c) => c.character_id));
	const seen = new Set();
	return cards.map((card) => {
		const first = fresh.has(card.character_id) && !seen.has(card.character_id);
		seen.add(card.character_id);
		return { ...card, is_new_character: first };
	});
}

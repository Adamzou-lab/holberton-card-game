import { describe, expect, it } from 'vitest';
import { groupCopies, isStillValid, pickCopies, viewOf } from './trade-logic.js';

const card = (/** @type {string} */ id, /** @type {string} */ rarity_id, name = id) => ({
	id,
	name,
	rarity_id
});
const A = 'joueur-a';
const B = 'joueur-b';

describe('groupCopies', () => {
	const copies = [
		{ id: 'u1', card_id: 'c1', cards: card('c1', 'commune', 'Zoé') },
		{ id: 'u2', card_id: 'c2', cards: card('c2', 'rare', 'Alex') },
		{ id: 'u3', card_id: 'c1', cards: card('c1', 'commune', 'Zoé') },
		{ id: 'u4', card_id: 'c3', cards: card('c3', 'commune', 'Ana') }
	];
	it('regroupe les doublons et trie par rareté décroissante puis par nom', () => {
		const groups = groupCopies(copies, ['commune', 'rare']);
		expect(groups.map((g) => g.card.id)).toEqual(['c2', 'c3', 'c1']);
		expect(groups[2].copies).toEqual(['u1', 'u3']);
	});
	it('choisit le bon nombre d’exemplaires', () => {
		const groups = groupCopies(copies, ['commune', 'rare']);
		expect(
			pickCopies(
				groups,
				new Map([
					['c1', 2],
					['c2', 1]
				])
			)
		).toEqual(['u2', 'u1', 'u3']);
		expect(pickCopies(groups, new Map())).toEqual([]);
	});
});

/** @returns {import('./trade-logic.js').Trade} */
function trade(/** @type {any} */ over = {}) {
	return {
		id: 't1',
		status: 'pending',
		item_count: 2,
		proposer_id: A,
		recipient_id: B,
		created_at: '2026-10-17T10:00:00Z',
		proposer: { id: A, username: 'A', avatar_url: null },
		recipient: { id: B, username: 'B', avatar_url: null },
		trade_items: [
			{
				side: 'offered',
				user_card_id: 'u1',
				user_cards: { id: 'u1', owner_id: A, card_id: 'c1', cards: card('c1', 'rare') }
			},
			{
				side: 'requested',
				user_card_id: 'u2',
				user_cards: { id: 'u2', owner_id: B, card_id: 'c2', cards: card('c2', 'commune') }
			}
		],
		...over
	};
}

describe('isStillValid', () => {
	it('valide un échange dont les cartes n’ont pas bougé', () => {
		expect(isStillValid(trade())).toBe(true);
	});
	it('invalide un échange si une carte a changé de main ou a disparu', () => {
		const moved = trade();
		/** @type {any} */ (moved.trade_items[1].user_cards).owner_id = 'quelqu-un';
		expect(isStillValid(moved)).toBe(false);
		expect(isStillValid(trade({ item_count: 3 }))).toBe(false);
	});
});

describe('viewOf', () => {
	it('donne le point de vue de celui qui propose et de celui qui reçoit', () => {
		const mine = viewOf(trade(), A);
		expect(mine.incoming).toBe(false);
		expect(mine.partner.id).toBe(B);
		expect(mine.give.map((c) => c.id)).toEqual(['c1']);
		expect(mine.get.map((c) => c.id)).toEqual(['c2']);
		const theirs = viewOf(trade(), B);
		expect(theirs.incoming).toBe(true);
		expect(theirs.give.map((c) => c.id)).toEqual(['c2']);
	});
	it('reconnaît un cadeau', () => {
		const gift = trade({ item_count: 1 });
		gift.trade_items = gift.trade_items.slice(0, 1);
		expect(viewOf(gift, B).gift).toBe(true);
		expect(viewOf(trade(), B).gift).toBe(false);
	});
});

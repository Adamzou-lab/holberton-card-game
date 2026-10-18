// Logique des échanges sans effet de bord (testée dans trade-logic.spec.js).

/**
 * @typedef {{ id: string, name: string, title?: string | null, subtitle?: string | null,
 *   booster_id?: string, rarity_id: string,
 *   image_path?: string | null, stat_1?: number | null, stat_2?: number | null }} CardInfo
 * @typedef {{ id: string, owner_id?: string, card_id: string, cards: CardInfo }} OwnedCopy
 * @typedef {{ card: CardInfo, copies: string[] }} CardGroup
 * @typedef {{ side: 'offered' | 'requested', user_card_id: string,
 *   user_cards: { id: string, owner_id: string, card_id: string, cards: CardInfo } | null }} TradeItem
 * @typedef {{ id: string, status: string, item_count: number, proposer_id: string, recipient_id: string,
 *   created_at: string, resolved_at?: string | null,
 *   proposer: { id: string, username: string, avatar_url: string | null },
 *   recipient: { id: string, username: string, avatar_url: string | null },
 *   trade_items: TradeItem[] }} Trade
 */

/**
 * Regroupe les exemplaires par carte, de la rareté la plus haute à la plus basse puis par nom.
 * @param {OwnedCopy[]} copies
 * @param {string[]} rarityOrder identifiants de rareté, de la plus basse à la plus haute
 * @returns {CardGroup[]}
 */
export function groupCopies(copies, rarityOrder) {
	const rank = new Map(rarityOrder.map((id, i) => [id, i]));
	/** @type {Map<string, CardGroup>} */
	const groups = new Map();
	for (const copy of copies) {
		if (!copy.cards) continue;
		const group = groups.get(copy.card_id) ?? { card: copy.cards, copies: [] };
		group.copies.push(copy.id);
		groups.set(copy.card_id, group);
	}
	return [...groups.values()].sort(
		(a, b) =>
			(rank.get(b.card.rarity_id) ?? 0) - (rank.get(a.card.rarity_id) ?? 0) ||
			a.card.name.localeCompare(b.card.name, 'fr')
	);
}

/**
 * Exemplaires choisis : les n premiers de chaque carte sélectionnée.
 * @param {CardGroup[]} groups
 * @param {Map<string, number>} selection nombre d'exemplaires choisis par carte
 */
export function pickCopies(groups, selection) {
	return groups.flatMap((g) => g.copies.slice(0, selection.get(g.card.id) ?? 0));
}

/**
 * Un échange en attente est encore réalisable si chaque carte est toujours chez la bonne personne.
 * @param {Trade} trade
 */
export function isStillValid(trade) {
	if (trade.trade_items.length !== trade.item_count) return false;
	return trade.trade_items.every((item) => {
		const owner = item.user_cards?.owner_id;
		return item.side === 'offered' ? owner === trade.proposer_id : owner === trade.recipient_id;
	});
}

/**
 * Point de vue d'un joueur sur un échange : ce qu'il donne, ce qu'il reçoit, avec qui.
 * @param {Trade} trade
 * @param {string} uid
 */
export function viewOf(trade, uid) {
	const iPropose = trade.proposer_id === uid;
	const cardsOf = (/** @type {'offered' | 'requested'} */ side) =>
		trade.trade_items
			.filter((i) => i.side === side && i.user_cards?.cards)
			.map((i) => /** @type {CardInfo} */ (i.user_cards?.cards));
	return {
		incoming: !iPropose,
		partner: iPropose ? trade.recipient : trade.proposer,
		give: cardsOf(iPropose ? 'offered' : 'requested'),
		get: cardsOf(iPropose ? 'requested' : 'offered'),
		gift: trade.trade_items.every((i) => i.side === 'offered')
	};
}

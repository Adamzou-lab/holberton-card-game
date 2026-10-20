import { supabase } from './supabase.js';

// Accès aux données des échanges. Les règles RLS limitent les échanges visibles à ceux du joueur.

const CARD_FIELDS =
	'id, character_id, booster_id, name, title, subtitle, rarity_id, image_path, stat_1, stat_2';

const TRADE_SELECT = `id, status, item_count, proposer_id, recipient_id, created_at, resolved_at,
	proposer:profiles!trades_proposer_id_fkey(id, username, avatar_url),
	recipient:profiles!trades_recipient_id_fkey(id, username, avatar_url),
	trade_items(side, user_card_id, user_cards(id, owner_id, card_id, cards(${CARD_FIELDS})))`;

/** @param {{ error: any }} res */
function check(res) {
	if (res.error) throw new Error(res.error.message);
	return res;
}

/** @returns {Promise<import('./trade-logic.js').Trade[]>} */
export async function loadTrades() {
	const res = check(
		await supabase
			.from('trades')
			.select(TRADE_SELECT)
			.order('created_at', { ascending: false })
			.limit(100)
	);
	return /** @type {any} */ (res).data ?? [];
}

/**
 * Exemplaires déjà engagés dans une offre en cours (parmi les échanges visibles du joueur) :
 * on ne les propose pas une seconde fois.
 * @returns {Promise<Set<string>>}
 */
export async function loadEngagedCopies() {
	const res = check(
		await supabase
			.from('trade_items')
			.select('user_card_id, trades!inner(status)')
			.eq('trades.status', 'pending')
	);
	const rows = /** @type {{ user_card_id: string }[]} */ (/** @type {any} */ (res).data ?? []);
	return new Set(rows.map((r) => r.user_card_id));
}

/** @param {string} uid @returns {Promise<import('./trade-logic.js').OwnedCopy[]>} */
export async function loadCopiesOf(uid) {
	const res = check(
		await supabase
			.from('user_cards')
			.select(`id, card_id, cards(${CARD_FIELDS})`)
			.eq('owner_id', uid)
	);
	return /** @type {any} */ (res).data ?? [];
}

/** @param {string} id */
export async function loadProfile(id) {
	const res = check(
		await supabase
			.from('profiles')
			.select('id, username, nickname, avatar_url, created_at')
			.eq('id', id)
			.maybeSingle()
	);
	return /** @type {{ id: string, username: string, nickname: string, avatar_url: string | null, created_at: string } | null} */ (
		/** @type {any} */ (res).data
	);
}

/**
 * Joueurs qui possèdent une carte, avec leur nombre d'exemplaires (les plus fournis d'abord).
 * @param {string} cardId
 * @param {string} exceptUid
 */
export async function loadOwners(cardId, exceptUid) {
	const res = check(
		await supabase
			.from('user_cards')
			.select('owner_id, profiles(id, username, nickname, avatar_url)')
			.eq('card_id', cardId)
	);
	/** @type {Map<string, { id: string, username: string, nickname: string, avatar_url: string | null, copies: number }>} */
	const owners = new Map();
	for (const row of /** @type {any[]} */ (/** @type {any} */ (res).data ?? [])) {
		if (row.owner_id === exceptUid || !row.profiles) continue;
		const o = owners.get(row.owner_id) ?? { ...row.profiles, copies: 0 };
		o.copies += 1;
		owners.set(row.owner_id, o);
	}
	return [...owners.values()].sort(
		(a, b) => b.copies - a.copies || a.username.localeCompare(b.username, 'fr')
	);
}

/**
 * @param {string} recipient
 * @param {string[]} offered exemplaires donnés
 * @param {string[]} requested exemplaires demandés (vide pour un cadeau)
 */
export async function proposeTrade(recipient, offered, requested) {
	const { data, error } = await supabase.rpc('propose_trade', {
		p_recipient: recipient,
		p_offered: offered,
		p_requested: requested
	});
	if (error) throw new Error(error.message);
	return /** @type {string} */ (data);
}

/** @param {string} id @param {boolean} accept @returns {Promise<'accepted' | 'declined' | 'invalid'>} */
export async function respondTrade(id, accept) {
	const { data, error } = await supabase.rpc('respond_trade', { p_trade: id, p_accept: accept });
	if (error) throw new Error(error.message);
	return data;
}

/** @param {string} id */
export async function cancelTrade(id) {
	const { error } = await supabase.rpc('cancel_trade', { p_trade: id });
	if (error) throw new Error(error.message);
}

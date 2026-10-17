// Logique des amis sans effet de bord (testée dans friend-logic.spec.js).

/**
 * @typedef {{ id: string, username: string, nickname: string, avatar_url: string | null }} PlayerRef
 * @typedef {{ id: string, status: 'pending' | 'accepted', requester_id: string, addressee_id: string,
 *   created_at: string, requester: PlayerRef, addressee: PlayerRef }} Friendship
 * @typedef {'self' | 'friend' | 'incoming' | 'outgoing' | 'none'} Relation
 */

export const NICKNAME_PATTERN = /^[a-z0-9_.]{3,20}$/;

/**
 * Pseudo tel que le serveur l'enregistre : sans espaces ni « @ », en minuscules.
 * @param {string} input
 */
export function normalizeNickname(input) {
	return (input ?? '').trim().replace(/^@+/, '').toLowerCase();
}

/** @param {string} input */
export function isValidNickname(input) {
	return NICKNAME_PATTERN.test(normalizeNickname(input));
}

/**
 * Range les relations d'un joueur : amis, demandes reçues, demandes envoyées.
 * @param {Friendship[]} rows
 * @param {string} uid
 */
export function splitFriendships(rows, uid) {
	const other = (/** @type {Friendship} */ f) =>
		f.requester_id === uid ? f.addressee : f.requester;
	const byName = (/** @type {{ player: PlayerRef }} */ a, /** @type {{ player: PlayerRef }} */ b) =>
		a.player.username.localeCompare(b.player.username, 'fr');
	const view = (/** @type {Friendship} */ f) => ({
		id: f.id,
		player: other(f),
		since: f.created_at
	});
	return {
		friends: rows
			.filter((f) => f.status === 'accepted')
			.map(view)
			.sort(byName),
		incoming: rows.filter((f) => f.status === 'pending' && f.addressee_id === uid).map(view),
		outgoing: rows.filter((f) => f.status === 'pending' && f.requester_id === uid).map(view)
	};
}

/**
 * Relation entre le joueur connecté et un autre joueur.
 * @param {Friendship[]} rows
 * @param {string} uid
 * @param {string} otherId
 * @returns {Relation}
 */
export function relationWith(rows, uid, otherId) {
	if (uid === otherId) return 'self';
	const f = rows.find(
		(r) =>
			(r.requester_id === uid && r.addressee_id === otherId) ||
			(r.requester_id === otherId && r.addressee_id === uid)
	);
	if (!f) return 'none';
	if (f.status === 'accepted') return 'friend';
	return f.requester_id === uid ? 'outgoing' : 'incoming';
}

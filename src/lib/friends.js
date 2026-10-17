import { supabase } from './supabase.js';

// Accès aux données des amis. Les règles RLS limitent les relations visibles à celles du joueur.

const PLAYER = 'id, username, nickname, avatar_url';
const FRIENDSHIP_SELECT = `id, status, requester_id, addressee_id, created_at,
	requester:profiles!friendships_requester_id_fkey(${PLAYER}),
	addressee:profiles!friendships_addressee_id_fkey(${PLAYER})`;

/** @param {string} name @param {Record<string, unknown>} args */
async function call(name, args) {
	const { data, error } = await supabase.rpc(name, args);
	if (error) throw new Error(error.message);
	return data;
}

/** @returns {Promise<import('./friend-logic.js').Friendship[]>} */
export async function loadFriendships() {
	const { data, error } = await supabase
		.from('friendships')
		.select(FRIENDSHIP_SELECT)
		.order('created_at', { ascending: false });
	if (error) throw new Error(error.message);
	return /** @type {any} */ (data) ?? [];
}

/** @param {string} nickname @returns {Promise<'requested' | 'accepted'>} */
export const sendFriendRequest = (nickname) =>
	call('send_friend_request', { p_nickname: nickname });

/** @param {string} id @param {boolean} accept */
export const respondFriendRequest = (id, accept) =>
	call('respond_friend_request', { p_id: id, p_accept: accept });

/** @param {string} id */
export const cancelFriendRequest = (id) => call('cancel_friend_request', { p_id: id });

/** @param {string} friendId */
export const removeFriend = (friendId) => call('remove_friend', { p_friend: friendId });

/** @param {string} nickname @returns {Promise<string>} */
export const setNickname = (nickname) => call('set_nickname', { p_nickname: nickname });

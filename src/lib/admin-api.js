import { supabase } from './supabase.js';
import { countByCard } from './format.js';
import { refreshCatalog } from './game.svelte.js';

/**
 * @typedef {{
 *   id?: string, name: string, subtitle: string | null, description: string | null,
 *   rarity_id: string, image_path: string | null, is_active: boolean,
 *   stat_1: number | null, stat_2: number | null
 * }} CardRow
 */

const BUCKET = 'card-images';

/** @param {{ error: any }} res */
function check(res) {
	if (res.error) throw new Error(res.error.message);
	return res;
}

/** Tout ce dont la page d'administration a besoin. Les règles RLS réservent les brouillons à l'admin. */
export async function loadAdminData() {
	const [cards, owned, rarities, settings] = await Promise.all([
		supabase.from('cards').select('*').order('created_at', { ascending: false }),
		supabase.from('user_cards').select('card_id'),
		supabase.from('rarities').select('*').order('sort_order'),
		supabase.from('game_settings').select('*').single()
	]);
	check(cards);
	check(owned);
	check(rarities);
	check(settings);
	return {
		cards: /** @type {(CardRow & { id: string })[]} */ (cards.data ?? []),
		copies: countByCard(owned.data ?? []),
		rarities: rarities.data ?? [],
		settings: settings.data
	};
}

/** @param {Blob} blob */
async function uploadPhoto(blob) {
	const path = `cards/${crypto.randomUUID()}.jpg`;
	check(await supabase.storage.from(BUCKET).upload(path, blob, { contentType: 'image/jpeg' }));
	return path;
}

/** @param {string | null | undefined} path */
async function removePhoto(path) {
	if (path) await supabase.storage.from(BUCKET).remove([path]);
}

/**
 * Crée ou met à jour une carte. Si une nouvelle photo est fournie, elle remplace l'ancienne.
 * @param {CardRow} card
 * @param {Blob | null} photo
 */
export async function saveCard(card, photo) {
	const oldPath = card.image_path;
	const image_path = photo ? await uploadPhoto(photo) : oldPath;
	const row = {
		name: card.name.trim(),
		subtitle: card.subtitle?.trim() || null,
		description: card.description?.trim() || null,
		rarity_id: card.rarity_id,
		is_active: card.is_active,
		stat_1: card.stat_1,
		stat_2: card.stat_2,
		image_path
	};
	try {
		const res = card.id
			? await supabase.from('cards').update(row).eq('id', card.id).select().single()
			: await supabase.from('cards').insert(row).select().single();
		check(res);
		if (photo && oldPath && oldPath !== image_path) await removePhoto(oldPath);
		return res.data;
	} catch (e) {
		// La carte n'a pas été enregistrée : on ne garde pas la photo envoyée pour rien.
		if (photo) await removePhoto(image_path);
		throw e;
	}
}

/**
 * Supprime une carte que personne ne possède (sinon, il faut la retirer du jeu).
 * @param {{ id: string, image_path: string | null }} card
 */
export async function deleteCard(card) {
	const { count } = await supabase
		.from('user_cards')
		.select('id', { count: 'exact', head: true })
		.eq('card_id', card.id);
	if (count) throw new Error(`${count} exemplaire(s) existent : retire plutôt la carte du jeu.`);
	check(await supabase.from('cards').delete().eq('id', card.id));
	await removePhoto(card.image_path);
}

/** @param {string[]} ids */
export async function activateCards(ids) {
	check(await supabase.from('cards').update({ is_active: true }).in('id', ids));
}

/**
 * Enregistre toutes les raretés (nom, couleur, poids, ordre).
 * @param {{ id: string, name: string, color: string, drop_weight: number, sort_order: number }[]} rarities
 */
export async function saveRarities(rarities) {
	check(await supabase.from('rarities').upsert(rarities));
	await refreshCatalog();
}

/** @param {string} id */
export async function deleteRarity(id) {
	check(await supabase.from('rarities').delete().eq('id', id));
	await refreshCatalog();
}

/**
 * @param {{ booster_size: number, cooldown_hours: number, max_trade_items: number, stat_labels: string[], pity_threshold: number }} s
 */
export async function saveSettings(s) {
	check(
		await supabase
			.from('game_settings')
			.update({
				booster_size: s.booster_size,
				booster_cooldown: `${s.cooldown_hours} hours`,
				max_trade_items: s.max_trade_items,
				pity_threshold: s.pity_threshold,
				stat_labels: s.stat_labels.map((l) => l.trim().toUpperCase())
			})
			.eq('id', true)
	);
	await refreshCatalog();
}

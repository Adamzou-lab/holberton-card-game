import { supabase } from './supabase.js';
import { refreshCatalog } from './game.svelte.js';

/**
 * @typedef {{
 *   id?: string, character_id: string, booster_id: string, name: string, title: string | null,
 *   subtitle: string | null,
 *   description: string | null, rarity_id: string, image_path: string | null, is_active: boolean,
 *   stat_1: number | null, stat_2: number | null
 * }} CardRow
 * @typedef {{ id?: string, name: string, category_id: string, promo: string | null }} CharacterRow
 * @typedef {{ id: string, name: string, sort_order: number }} CategoryRow
 * @typedef {{
 *   id: string, name: string, color: string, tagline: string | null, is_secret: boolean,
 *   is_active: boolean, sort_order: number
 * }} BoosterRow
 * @typedef {{
 *   id: string, title: string, body: string, gift_boosters: number, starts_at: string,
 *   ends_at: string | null, created_at: string
 * }} AnnouncementRow
 * @typedef {{
 *   id: string, name: string, rarity_id: string, multiplier: number, starts_at: string,
 *   ends_at: string, created_at: string
 * }} RateEventRow
 * @typedef {{
 *   id: string, user_id: string, title: string, body: string, created_at: string,
 *   read_at: string | null
 * }} NotificationRow
 * @typedef {{ id: string, username: string }} PlayerRow
 */

const BUCKET = 'card-images';

/**
 * @template {{ error: any }} T
 * @param {T} res
 * @returns {T}
 */
function check(res) {
	if (res.error) throw new Error(res.error.message);
	return res;
}

/** Tout ce dont la page d'administration a besoin. Les règles RLS réservent les brouillons à l'admin. */
export async function loadAdminData() {
	const [cards, characters, categories, boosters, owned, rarities, settings] = await Promise.all([
		supabase.from('cards').select('*').order('created_at', { ascending: false }),
		supabase.from('characters').select('id, name, category_id, promo').order('name'),
		supabase.from('character_categories').select('*').order('sort_order'),
		supabase.from('boosters').select('*').order('sort_order'),
		supabase.rpc('admin_copy_counts'),
		supabase.from('rarities').select('*').order('sort_order'),
		supabase.from('game_settings').select('*').single()
	]);
	for (const res of [cards, characters, categories, boosters, owned, rarities, settings])
		check(res);
	return {
		cards: /** @type {(CardRow & { id: string })[]} */ (cards.data ?? []),
		characters: /** @type {(CharacterRow & { id: string })[]} */ (characters.data ?? []),
		categories: /** @type {CategoryRow[]} */ (categories.data ?? []),
		boosters: /** @type {BoosterRow[]} */ (boosters.data ?? []),
		copies: new Map(
			(owned.data ?? []).map((/** @type {{ card_id: string, copies: number }} */ r) => [
				r.card_id,
				Number(r.copies)
			])
		),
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
 * Crée ou met à jour un personnage. Ses cartes reprennent son nom et sa promo.
 * @param {CharacterRow} character
 * @returns {Promise<CharacterRow & { id: string }>}
 */
export async function saveCharacter(character) {
	const row = {
		name: character.name.trim(),
		category_id: character.category_id,
		promo: character.promo?.trim() || null
	};
	const res = character.id
		? await supabase
				.from('characters')
				.update(row)
				.eq('id', character.id)
				.select('id, name, category_id, promo')
				.single()
		: await supabase.from('characters').insert(row).select('id, name, category_id, promo').single();
	if (res.error?.code === '23505') throw new Error(`« ${row.name} » existe déjà.`);
	return /** @type {CharacterRow & { id: string }} */ (check(res).data);
}

/**
 * Supprime un personnage et ses cartes, si aucune n'est possédée par un joueur.
 * Le contrôle se fait en une seule requête, avant toute suppression.
 * @param {string} id
 * @param {{ id: string, image_path: string | null }[]} versions
 */
export async function deleteCharacter(id, versions) {
	if (versions.length) {
		const { count, error } = await supabase
			.from('user_cards')
			.select('id', { count: 'exact', head: true })
			.in(
				'card_id',
				versions.map((v) => v.id)
			);
		if (error) throw new Error('Impossible de vérifier les exemplaires : réessaie.');
		if (count)
			throw new Error(`${count} exemplaire(s) existent : retire plutôt les cartes du jeu.`);
	}
	for (const card of versions) await deleteCardRow(card);
	check(await supabase.from('characters').delete().eq('id', id));
}

/** @param {CategoryRow[]} categories */
export async function saveCategories(categories) {
	check(await supabase.from('character_categories').upsert(categories));
	await refreshCatalog();
}

/** @param {BoosterRow[]} boosters */
export async function saveBoosters(boosters) {
	check(await supabase.from('boosters').upsert(boosters));
	await refreshCatalog();
}

/** @param {string} id */
export async function deleteBooster(id) {
	check(await supabase.from('boosters').delete().eq('id', id));
	await refreshCatalog();
}

/**
 * Crée ou met à jour une carte. Si une nouvelle photo est fournie, elle remplace l'ancienne.
 * Le nom et la ligne du bas sont recopiés du personnage par la base.
 * @param {CardRow} card
 * @param {Blob | null} photo
 */
export async function saveCard(card, photo) {
	const oldPath = card.image_path;
	const image_path = photo ? await uploadPhoto(photo) : oldPath;
	const row = {
		character_id: card.character_id,
		booster_id: card.booster_id,
		title: card.title?.trim() || null,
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
		if (res.error?.code === '23505') {
			throw new Error('Ce personnage a déjà une carte de cette rareté dans ce booster.');
		}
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
	const { count, error } = await supabase
		.from('user_cards')
		.select('id', { count: 'exact', head: true })
		.eq('card_id', card.id);
	if (error) throw new Error('Impossible de vérifier les exemplaires : réessaie.');
	if (count) throw new Error(`${count} exemplaire(s) existent : retire plutôt la carte du jeu.`);
	await deleteCardRow(card);
}

/**
 * Supprime la ligne d'une carte et sa photo, sans recompter les exemplaires.
 * La base refuse (23503) une carte encore possédée.
 * @param {{ id: string, image_path: string | null }} card
 */
async function deleteCardRow(card) {
	const res = await supabase.from('cards').delete().eq('id', card.id);
	if (res.error?.code === '23503') {
		throw new Error('Des joueurs possèdent cette carte : retire-la plutôt du jeu.');
	}
	check(res);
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
 * @param {{
 *   booster_size: number, cooldown_hours: number, max_trade_items: number, stat_labels: string[],
 *   pity_threshold: number, booster_price: number
 * }} s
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
				booster_price: s.booster_price,
				stat_labels: s.stat_labels.map((l) => l.trim().toUpperCase())
			})
			.eq('id', true)
	);
	await refreshCatalog();
}

/**
 * Annonces, événements de taux, nombre de joueurs ayant récupéré le cadeau de chaque annonce,
 * dernières notifications privées envoyées, et joueurs à qui en envoyer.
 * @returns {Promise<{
 *   announcements: AnnouncementRow[], rateEvents: RateEventRow[], claims: Map<string, number>,
 *   notifications: NotificationRow[], players: PlayerRow[]
 * }>}
 */
export async function loadEvents() {
	const [announcements, rateEvents, claimed, notifications, players] = await Promise.all([
		supabase.from('announcements').select('*').order('starts_at', { ascending: false }),
		supabase.from('rate_events').select('*').order('starts_at', { ascending: false }),
		supabase.from('announcement_claims').select('announcement_id'),
		supabase.from('notifications').select('*').order('created_at', { ascending: false }).limit(30),
		supabase.from('profiles').select('id, username').order('username')
	]);
	for (const res of [announcements, rateEvents, claimed, notifications, players]) check(res);
	/** @type {Map<string, number>} */
	const claims = new Map();
	for (const c of claimed.data ?? []) {
		claims.set(c.announcement_id, (claims.get(c.announcement_id) ?? 0) + 1);
	}
	return {
		announcements: /** @type {AnnouncementRow[]} */ (announcements.data ?? []),
		rateEvents: /** @type {RateEventRow[]} */ (rateEvents.data ?? []),
		claims,
		notifications: /** @type {NotificationRow[]} */ (notifications.data ?? []),
		players: /** @type {PlayerRow[]} */ (players.data ?? [])
	};
}

/**
 * Crée une annonce, ou modifie celle dont l'id est fourni. Les dates sont au format ISO.
 * @param {{
 *   id?: string, title: string, body: string, gift_boosters: number, starts_at: string,
 *   ends_at: string | null
 * }} a
 */
export async function saveAnnouncement(a) {
	const row = {
		title: a.title.trim(),
		body: a.body.trim(),
		gift_boosters: a.gift_boosters,
		starts_at: a.starts_at,
		ends_at: a.ends_at || null
	};
	check(
		a.id
			? await supabase.from('announcements').update(row).eq('id', a.id)
			: await supabase.from('announcements').insert(row)
	);
}

/**
 * Supprime une annonce. Les cadeaux déjà récupérés restent acquis.
 * @param {string} id
 */
export async function deleteAnnouncement(id) {
	check(await supabase.from('announcements').delete().eq('id', id));
}

/**
 * Crée un événement de taux, ou modifie celui dont l'id est fourni. Les dates sont au format ISO.
 * @param {{
 *   id?: string, name: string, rarity_id: string, multiplier: number, starts_at: string,
 *   ends_at: string
 * }} e
 */
export async function saveRateEvent(e) {
	const row = {
		name: e.name.trim(),
		rarity_id: e.rarity_id,
		multiplier: e.multiplier,
		starts_at: e.starts_at,
		ends_at: e.ends_at
	};
	check(
		e.id
			? await supabase.from('rate_events').update(row).eq('id', e.id)
			: await supabase.from('rate_events').insert(row)
	);
	await refreshCatalog();
}

/** @param {string} id */
export async function deleteRateEvent(id) {
	check(await supabase.from('rate_events').delete().eq('id', id));
	await refreshCatalog();
}

/**
 * Envoie une notification privée : seul le joueur choisi la voit.
 * @param {{ user_id: string, title: string, body: string }} n
 */
export async function sendNotification(n) {
	check(
		await supabase
			.from('notifications')
			.insert({ user_id: n.user_id, title: n.title.trim(), body: n.body.trim() })
	);
}

/** @param {string} id */
export async function deleteNotification(id) {
	check(await supabase.from('notifications').delete().eq('id', id));
}

import { intervalToHours } from './admin.js';
import { parseDate } from './format.js';
import { supabase } from './supabase.js';

/**
 * @typedef {{
 *   id: string, username: string, nickname: string, avatar_url: string | null, is_admin: boolean,
 *   hippo_coins: number, gift_boosters: number
 * }} Profile
 * @typedef {{
 *   id: string, title: string, body: string, gift_boosters: number, starts_at: string,
 *   ends_at: string | null, claimed: boolean
 * }} Announcement
 * @typedef {{ id: string, title: string, body: string, created_at: string }} PlayerNotification
 * @typedef {{ id: string, name: string, rarity_id: string, multiplier: number, starts_at: string, ends_at: string }} RateEvent
 * @typedef {{
 *   id: string, name: string, color: string, drop_weight: number, sort_order: number,
 *   recycle_value?: number
 * }} Rarity
 * @typedef {{ id: string, name: string, sort_order: number }} Category
 * @typedef {{
 *   id: string, name: string, color: string, tagline: string | null, is_secret: boolean,
 *   is_active: boolean, sort_order: number, available: boolean, card_count: number | null,
 *   rarity_ids: string[] | null
 * }} Booster
 * @typedef {{
 *   ready: boolean,
 *   session: import('@supabase/supabase-js').Session | null,
 *   profile: Profile | null,
 *   rarities: Rarity[],
 *   categories: Category[],
 *   boosters: Booster[],
 *   statLabels: string[],
 *   maxTradeItems: number,
 *   pendingTrades: number,
 *   pendingFriends: number,
 *   boosterSize: number,
 *   boosterCooldownMs: number,
 *   boosterPrice: number,
 *   nextBoosterAt: number,
 *   pityLeft: number | null,
 *   clockOffset: number,
 *   loadError: string,
 *   catalogLoaded: boolean,
 *   announcements: Announcement[],
 *   notifications: PlayerNotification[],
 *   showAnnouncements: boolean,
 *   opening: boolean,
 *   keepPage: boolean,
 *   rateEvents: RateEvent[]
 * }} GameState
 */

// État partagé de l'application.
/** @type {GameState} */
export const game = $state({
	ready: false,
	session: null,
	profile: null,
	rarities: [],
	/** Catégories de personnages (étudiant, staff, invité). */
	categories: [],
	/** Boosters à thème (Holberton, Randonnée, Five, Mystère). */
	boosters: [],
	statLabels: ['POW', 'AURA'],
	maxTradeItems: 10,
	/** Offres d'échange reçues en attente (pastille de la barre). */
	pendingTrades: 0,
	/** Demandes d'ami reçues en attente. */
	pendingFriends: 0,
	boosterSize: 3,
	/** Délai entre deux boosters, en ms. */
	boosterCooldownMs: 5 * 3600 * 1000,
	/** Prix d'un booster en Hippo Coins. */
	boosterPrice: 100,
	nextBoosterAt: 0,
	/** Boosters restants avant la garantie de la rareté la plus haute (null : désactivée). */
	pityLeft: null,
	/** Écart serveur moins navigateur, en ms. */
	clockOffset: 0,
	/** Message à afficher si le jeu n'a pas pu se charger (réseau, serveur). */
	loadError: '',
	/** Vrai dès que la liste des boosters a été chargée : avant, on ne sait pas s'ils sont fermés. */
	catalogLoaded: false,
	/** Annonces en cours (avec leur cadeau éventuel, déjà récupéré ou non). */
	announcements: [],
	/** Notifications privées non lues (message de l'admin pour ce joueur seulement). */
	notifications: [],
	/** Ouvre la fenêtre des annonces à la demande (pastille « cadeau à récupérer »). */
	showAnnouncements: false,
	/** Vrai pendant l'ouverture d'un booster : les annonces attendent la fin de la révélation. */
	opening: false,
	/** Vrai tant que la page ne doit pas être rechargée (ouverture ou résumé d'un tirage). */
	keepPage: false,
	/** Événements de taux en cours ou à venir (Mythiques ×5 le week-end par exemple). */
	rateEvents: []
});

let started = false;

export function startGame() {
	if (started) return;
	started = true;
	// Si le serveur ne répond pas du tout, on le dit au lieu de laisser tourner le chargement.
	setTimeout(() => {
		if (!game.ready) game.loadError = 'Le jeu met du temps à répondre.';
	}, 10_000);
	supabase.auth.onAuthStateChange((_event, session) => {
		game.session = session;
		// supabase-js déconseille d'appeler l'API dans ce rappel : on diffère.
		setTimeout(refresh, 0);
	});
	// Retour sur l'onglet (téléphone déverrouillé, autre onglet) : délai, solde et pastilles à jour.
	document.addEventListener('visibilitychange', () => {
		if (document.visibilityState !== 'visible' || !game.session || !game.profile) return;
		refreshBoosterStatus();
		refreshProfile();
		refreshPendingTrades();
		refreshAnnouncements();
		refreshNotifications();
	});
	// Une annonce publiée arrive tout de suite chez les joueurs qui ont le site ouvert.
	supabase
		.channel('annonces')
		.on('postgres_changes', { event: '*', schema: 'public', table: 'announcements' }, () => {
			if (game.session) refreshAnnouncements();
		})
		.subscribe();
	// Une notification privée arrive tout de suite chez son destinataire (lui seul la reçoit).
	supabase
		.channel('notifications')
		.on('postgres_changes', { event: '*', schema: 'public', table: 'notifications' }, () => {
			if (game.session) refreshNotifications();
		})
		.subscribe();
	// Réglages, raretés, boosters et taux modifiés par l'admin : le catalogue suit sans rechargement.
	// Une sauvegarde de l'admin touche souvent plusieurs lignes : un seul rechargement pour le lot.
	/** @type {ReturnType<typeof setTimeout> | undefined} */
	let pending;
	const catalogChanged = () => {
		clearTimeout(pending);
		pending = setTimeout(() => {
			if (!game.session) return;
			refreshCatalog();
			refreshBoosterStatus();
		}, 1500);
	};
	const catalog = supabase.channel('catalogue');
	for (const table of ['game_settings', 'rarities', 'boosters', 'rate_events']) {
		catalog.on('postgres_changes', { event: '*', schema: 'public', table }, catalogChanged);
	}
	catalog.subscribe();
}

async function refresh() {
	if (!game.session) {
		game.profile = null;
		game.loadError = '';
		game.ready = true;
		return;
	}
	const uid = game.session.user.id;
	try {
		const [profile, catalogOk] = await Promise.all([
			supabase.from('profiles').select('*').eq('id', uid).single(),
			refreshCatalog(),
			refreshBoosterStatus(),
			refreshPendingTrades(),
			refreshAnnouncements(),
			refreshNotifications()
		]);
		if (profile.error || !profile.data) throw new Error('profil');
		game.profile = profile.data;
		// Chargé, même lentement : le bandeau d'attente disparaît, sauf si le catalogue a échoué.
		game.loadError = catalogOk ? '' : 'Le jeu ne répond pas pour le moment.';
	} catch {
		game.loadError = 'Le jeu ne répond pas pour le moment.';
	}
	game.ready = true;
}

/**
 * Raretés, catégories, boosters et noms des stats, à recharger après une modification dans l'administration.
 * @returns {Promise<boolean>} faux si une partie n'a pas pu être chargée
 */
export async function refreshCatalog() {
	const [rarities, categories, boosters, settings, rateEvents] = await Promise.all([
		supabase.from('rarities').select('*').order('sort_order'),
		supabase.from('character_categories').select('*').order('sort_order'),
		supabase.rpc('booster_list'),
		supabase
			.from('game_settings')
			.select('stat_labels, max_trade_items, booster_cooldown, booster_price')
			.single(),
		supabase
			.from('rate_events')
			.select('id, name, rarity_id, multiplier, starts_at, ends_at')
			.gt('ends_at', new Date().toISOString())
	]);
	if (!rateEvents.error) game.rateEvents = rateEvents.data ?? [];
	// En cas d'erreur, on garde le catalogue déjà chargé plutôt que de l'effacer.
	const ok = !rarities.error && !categories.error && !boosters.error && !settings.error;
	if (!ok) game.loadError = 'Le jeu ne répond pas pour le moment.';
	if (!rarities.error) game.rarities = rarities.data ?? [];
	if (!categories.error) game.categories = categories.data ?? [];
	if (!boosters.error) {
		game.boosters = boosters.data ?? [];
		game.catalogLoaded = true;
	}
	if (settings.data?.stat_labels) game.statLabels = settings.data.stat_labels;
	if (settings.data?.max_trade_items) game.maxTradeItems = settings.data.max_trade_items;
	if (settings.data?.booster_price) game.boosterPrice = settings.data.booster_price;
	if (settings.data?.booster_cooldown != null) {
		game.boosterCooldownMs = intervalToHours(settings.data.booster_cooldown) * 3600 * 1000;
	}
	return ok;
}

/** Annonces en cours et cadeaux déjà récupérés par le joueur. */
export async function refreshAnnouncements() {
	if (!game.session) return;
	const [list, claims] = await Promise.all([
		supabase
			.from('announcements')
			.select('id, title, body, gift_boosters, starts_at, ends_at')
			.order('starts_at', { ascending: false }),
		supabase
			.from('announcement_claims')
			.select('announcement_id')
			.eq('user_id', game.session.user.id)
	]);
	if (list.error || claims.error) return;
	const claimed = new Set((claims.data ?? []).map((c) => c.announcement_id));
	// L'admin lit toutes les annonces : sa fenêtre, comme celle des joueurs, ne garde que celles
	// en cours.
	const now = serverNow();
	game.announcements = (list.data ?? [])
		.filter(
			(a) =>
				parseDate(a.starts_at).getTime() <= now &&
				(!a.ends_at || parseDate(a.ends_at).getTime() > now)
		)
		.map((a) => ({ ...a, claimed: claimed.has(a.id) }));
}

/** Notifications privées non lues du joueur, de la plus ancienne à la plus récente. */
export async function refreshNotifications() {
	if (!game.session) return;
	// L'admin peut lire toutes les notifications : on ne garde que celles du joueur connecté.
	const { data, error } = await supabase
		.from('notifications')
		.select('id, title, body, created_at')
		.eq('user_id', game.session.user.id)
		.is('read_at', null)
		.order('created_at');
	if (!error) game.notifications = data ?? [];
}

/**
 * Marque des notifications comme lues : elles disparaissent de l'écran.
 * @param {string[]} ids
 */
export async function readNotifications(ids) {
	game.notifications = game.notifications.filter((n) => !ids.includes(n.id));
	await supabase.rpc('read_notifications', { p_ids: ids });
}

/**
 * Récupère le cadeau d'une annonce : il s'ajoute aux boosters offerts du joueur.
 * @param {string} id
 */
export async function claimAnnouncement(id) {
	const { error } = await supabase.rpc('claim_announcement', { p_id: id });
	await Promise.all([refreshProfile(), refreshAnnouncements()]);
	if (error) throw new Error(error.message);
}

/**
 * Multiplicateur de taux en cours pour une rareté (1 hors événement).
 * @param {string} rarityId
 * @param {number} [now]
 */
export function rateMultiplier(rarityId, now = serverNow()) {
	return game.rateEvents
		.filter(
			(e) =>
				e.rarity_id === rarityId &&
				parseDate(e.starts_at).getTime() <= now &&
				parseDate(e.ends_at).getTime() > now
		)
		.reduce((m, e) => m * Number(e.multiplier), 1);
}

export async function refreshPendingTrades() {
	if (!game.session) return;
	const uid = game.session.user.id;
	const [trades, friends] = await Promise.all([
		supabase
			.from('trades')
			.select('id', { count: 'exact', head: true })
			.eq('recipient_id', uid)
			.eq('status', 'pending'),
		supabase
			.from('friendships')
			.select('id', { count: 'exact', head: true })
			.eq('addressee_id', uid)
			.eq('status', 'pending')
	]);
	// Sur une erreur réseau, on garde les pastilles telles quelles plutôt que de les remettre à zéro.
	if (!trades.error) game.pendingTrades = trades.count ?? 0;
	if (!friends.error) game.pendingFriends = friends.count ?? 0;
}

/** Recharge le profil (après un changement de pseudo par exemple). */
export async function refreshProfile() {
	if (!game.session) return;
	const { data } = await supabase
		.from('profiles')
		.select('*')
		.eq('id', game.session.user.id)
		.single();
	if (data) game.profile = data;
}

export async function refreshBoosterStatus() {
	const { data: raw } = await supabase.rpc('booster_status').single();
	const data =
		/** @type {{ next_booster_at: string, server_now: string, booster_size: number, pity_left: number | null } | null} */ (
			raw
		);
	if (!data) return;
	game.nextBoosterAt = parseDate(data.next_booster_at).getTime();
	game.clockOffset = parseDate(data.server_now).getTime() - Date.now();
	game.boosterSize = data.booster_size;
	game.pityLeft = data.pity_left;
}

/** Heure du serveur estimée. */
export function serverNow() {
	return Date.now() + game.clockOffset;
}

export function signInWithDiscord() {
	return supabase.auth.signInWithOAuth({
		provider: 'discord',
		options: { redirectTo: `${location.origin}/auth/callback` }
	});
}

/** Comptes de test locaux uniquement (voir supabase/seed.sql).
 * @param {string} email
 * @param {string} password
 */
export function signInDev(email, password) {
	return supabase.auth.signInWithPassword({ email, password });
}

export function signOut() {
	return supabase.auth.signOut();
}

/**
 * @typedef {{
 *   user_card_id: string, card_id: string, character_id: string, booster_id: string,
 *   name: string, title: string | null,
 *   subtitle: string | null, rarity_id: string, image_path: string | null,
 *   stat_1: number | null, stat_2: number | null, is_new: boolean, is_new_character: boolean
 * }} DrawnCard
 */

/**
 * @param {string} boosterId
 * @returns {Promise<DrawnCard[]>}
 */
export async function openBooster(boosterId) {
	const { data, error } = await supabase.rpc('open_booster', { p_booster: boosterId });
	await refreshBoosterStatus();
	if (error) throw error;
	return data;
}

/**
 * Ouvre un booster offert (cadeau d'une annonce) : sans délai et sans Hippo Coins.
 * @param {string} boosterId
 * @returns {Promise<DrawnCard[]>}
 */
export async function openGiftBooster(boosterId) {
	const { data, error } = await supabase.rpc('open_gift_booster', { p_booster: boosterId });
	await Promise.all([refreshProfile(), refreshBoosterStatus()]);
	if (error) throw error;
	return data;
}

/**
 * Achète et ouvre de 1 à 5 boosters avec des Hippo Coins (sans toucher au délai du gratuit).
 * @param {string} boosterId
 * @param {number} count
 * @returns {Promise<(DrawnCard & { pack: number })[]>}
 */
export async function buyBoosters(boosterId, count) {
	const { data, error } = await supabase.rpc('buy_boosters', {
		p_booster: boosterId,
		p_count: count
	});
	// Solde et compteur de garantie ont changé.
	await Promise.all([refreshProfile(), refreshBoosterStatus()]);
	if (error) throw error;
	return data;
}

/**
 * Doublons recyclables (tous, ou ceux d'une carte) et Hippo Coins qu'ils rapportent.
 * @param {string | null} [cardId]
 * @returns {Promise<{ copies: number, coins: number }>}
 */
export async function recyclePreview(cardId = null) {
	const { data, error } = await supabase.rpc('recycle_preview', { p_card_id: cardId }).single();
	if (error) throw error;
	return /** @type {{ copies: number, coins: number }} */ (data);
}

/**
 * Doublons recyclables par rareté (seules les raretés qui en ont) et Hippo Coins qu'ils rapportent.
 * @returns {Promise<{ rarity_id: string, copies: number, coins: number }[]>}
 */
export async function recyclePreviewByRarity() {
	const { data, error } = await supabase.rpc('recycle_preview_by_rarity');
	if (error) throw error;
	return data ?? [];
}

/**
 * Recycle les doublons (tous, ou ceux d'une carte) : on garde toujours un exemplaire.
 * rarityIds limite le recyclage à ces raretés (toutes si absent).
 * @param {string | null} [cardId]
 * @param {string[] | null} [rarityIds]
 * @returns {Promise<{ copies: number, coins: number }>}
 */
export async function recycleDuplicates(cardId = null, rarityIds = null) {
	const { data, error } = await supabase
		.rpc('recycle_duplicates', { p_card_id: cardId, p_rarity_ids: rarityIds })
		.single();
	await refreshProfile();
	if (error) throw error;
	return /** @type {{ copies: number, coins: number }} */ (data);
}

/** @param {string | null | undefined} id */
export function boosterOf(id) {
	return game.boosters.find((b) => b.id === id);
}

/**
 * Une carte est visible du joueur s'il la possède, ou si elle est en jeu dans un booster connu et
 * non secret. Si la liste des boosters manque, on cache plutôt que de dévoiler le Mystère.
 * @param {{ is_active: boolean, booster_id?: string | null }} card
 * @param {boolean} owned
 */
export function isCardVisible(card, owned) {
	if (owned) return true;
	const booster = boosterOf(card.booster_id);
	return card.is_active && !!booster && !booster.is_secret;
}

/** @param {string} id */
export function categoryOf(id) {
	return game.categories.find((c) => c.id === id);
}

/** @param {string} id */
export function rarityOf(id) {
	return game.rarities.find((r) => r.id === id);
}

/**
 * Rang de la rareté : 0 pour la plus basse.
 * @param {string} id
 */
export function rarityLevel(id) {
	return Math.max(
		0,
		game.rarities.findIndex((r) => r.id === id)
	);
}

/** @param {string} id */
export function isTopRarity(id) {
	return game.rarities.length > 1 && rarityLevel(id) === game.rarities.length - 1;
}

// Les images sont dans un bucket privé : on demande des liens signés, gardés en cache.
// 24 h : une page laissée ouverte longtemps (révélation en pause, admin) garde ses images.
const URL_LIFETIME_S = 86_400;
/** @type {Map<string, { url: string, expires: number }>} */
const urlCache = new Map();

/**
 * @template {{ image_path?: string | null }} T
 * @param {T[]} cards
 * @returns {Promise<(T & { image_url: string | null | undefined })[]>}
 */
export async function withImageUrls(cards) {
	const now = Date.now();
	/** @type {string[]} */
	const missing = [];
	for (const { image_path: path } of cards) {
		if (path && !missing.includes(path) && !((urlCache.get(path)?.expires ?? 0) > now))
			missing.push(path);
	}
	if (missing.length) {
		const { data } = await supabase.storage
			.from('card-images')
			.createSignedUrls(missing, URL_LIFETIME_S);
		for (const item of data ?? []) {
			if (item.signedUrl && item.path) {
				urlCache.set(item.path, {
					url: item.signedUrl,
					expires: now + (URL_LIFETIME_S - 60) * 1000
				});
			}
		}
	}
	return cards.map((c) => ({
		...c,
		image_url: c.image_path ? urlCache.get(c.image_path)?.url : null
	}));
}

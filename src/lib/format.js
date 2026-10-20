/**
 * Temps restant lisible, ex. « 42 min 05 s ».
 * @param {number} ms
 */
export function formatCountdown(ms) {
	if (ms <= 0) return 'maintenant';
	const total = Math.ceil(ms / 1000);
	const h = Math.floor(total / 3600);
	const m = Math.floor((total % 3600) / 60);
	const s = total % 60;
	if (h > 0) return `${h} h ${String(m).padStart(2, '0')} min`;
	if (m > 0) return `${m} min ${String(s).padStart(2, '0')} s`;
	return `${s} s`;
}

/**
 * Initiales affichées quand une carte n'a pas encore d'image.
 * @param {string | null | undefined} name
 */
export function initials(name) {
	return (name ?? '')
		.split(/\s+/)
		.filter((w) => /^\p{L}/u.test(w))
		.slice(0, 2)
		.map((w) => w[0].toUpperCase())
		.join('');
}

/**
 * Ordre de révélation : de la rareté la plus basse à la plus haute, pour garder le meilleur pour la fin.
 * @template {{ rarity_id: string }} T
 * @param {T[]} cards
 * @param {{ id: string }[]} rarities triées par sort_order
 */
export function sortForReveal(cards, rarities) {
	const rank = new Map(rarities.map((r, i) => [r.id, i]));
	return cards
		.map((card, i) => ({ card, i }))
		.sort(
			(a, b) => (rank.get(a.card.rarity_id) ?? 0) - (rank.get(b.card.rarity_id) ?? 0) || a.i - b.i
		)
		.map(({ card }) => card);
}

/**
 * Nombre d'exemplaires possédés par carte du catalogue.
 * @param {{ card_id: string }[]} userCards
 * @returns {Map<string, number>}
 */
export function countByCard(userCards) {
	const counts = new Map();
	for (const { card_id } of userCards) counts.set(card_id, (counts.get(card_id) ?? 0) + 1);
	return counts;
}

/**
 * Date de la base (« 2026-10-20T10:00:00.123456+00:00 ») lue de façon sûre : certains navigateurs,
 * dont Safari, refusent plus de 3 décimales de secondes.
 * @param {string | number | Date} value
 */
export function parseDate(value) {
	if (typeof value !== 'string') return new Date(value);
	return new Date(
		value
			.replace(/(\.\d{3})\d+/, '$1')
			.replace(' ', 'T')
			.replace(/([+-]\d{2})$/, '$1:00')
	);
}

/**
 * Date relative courte : « à l'instant », « il y a 5 min », « il y a 3 h », « il y a 2 j ».
 * @param {string | number | Date} date
 * @param {number} [now]
 */
export function timeAgo(date, now = Date.now()) {
	const s = Math.max(0, Math.round((now - parseDate(date).getTime()) / 1000));
	if (s < 60) return "à l'instant";
	if (s < 3600) return `il y a ${Math.floor(s / 60)} min`;
	if (s < 86400) return `il y a ${Math.floor(s / 3600)} h`;
	return `il y a ${Math.floor(s / 86400)} j`;
}

/**
 * « de » élidé devant une voyelle : « d'Adam », « de Noham ».
 * @param {string} name
 */
export function deName(name) {
	return /^[aeiouyàâäéèêëîïôöùûü]/i.test(name.trim()) ? `d'${name.trim()}` : `de ${name.trim()}`;
}

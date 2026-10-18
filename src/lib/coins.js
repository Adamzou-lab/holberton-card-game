// Hippo Coins : calculs sans effet de bord (testés dans coins.spec.js).

/** Nombre maximum de boosters achetés en une fois. */
export const MAX_BUY = 5;

/**
 * Propositions d'achat : x1, la moitié du maximum et le maximum (plafonné à 5), sans doublon.
 * Ex. 650 HC à 100 HC le booster : [1, 3, 5] ; 400 HC : [1, 2, 4] ; 150 HC : [1] ; 50 HC : [].
 * @param {number} coins solde du joueur
 * @param {number} price prix d'un booster
 * @returns {number[]}
 */
export function buyOptions(coins, price) {
	if (!(price > 0)) return [];
	const max = Math.min(MAX_BUY, Math.floor(coins / price));
	if (max < 1) return [];
	return [...new Set([1, Math.ceil(max / 2), max])];
}

/**
 * Solde lisible : « 1 250 HC ».
 * @param {number | null | undefined} coins
 */
export function formatCoins(coins) {
	return `${(coins ?? 0).toLocaleString('fr-FR')} HC`;
}

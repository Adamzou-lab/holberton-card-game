// Intensité des effets de révélation selon la rareté (testé dans rarity-fx.spec.js).
// Six niveaux, de 0 (aucun effet) à 5 (mise en scène maximale). Les raretés du jeu étant
// réglables, on place toujours la plus haute au niveau 5 et la suivante au niveau 4.

const TABLE = {
	1: [0],
	2: [0, 5],
	3: [0, 4, 5],
	4: [0, 2, 4, 5],
	5: [0, 2, 3, 4, 5],
	6: [0, 1, 2, 3, 4, 5]
};

/**
 * @param {number} rank rang de la rareté, 0 pour la plus commune
 * @param {number} count nombre de raretés du jeu
 */
export function tierOf(rank, count) {
	if (count <= 0 || rank < 0) return 0;
	const table = TABLE[/** @type {keyof typeof TABLE} */ (count)];
	if (table) return table[Math.min(rank, count - 1)];
	if (rank >= count - 1) return 5;
	if (rank === count - 2) return 4;
	return Math.min(3, Math.round((rank * 3) / Math.max(1, count - 3)));
}

/** Durée du retournement (ms) : plus la carte est rare, plus elle se fait attendre. */
export const FLIP_MS = [420, 460, 560, 760, 1200, 1800];

/** Moment des effets de révélation, en fraction de la durée du retournement. */
export const REVEAL_AT = 0.55;

/** Durée du suspense avant le retournement (ms), niveaux 4 et 5. */
export const SUSPENSE_MS = [0, 0, 0, 0, 750, 1100];

/** Nombre de particules de la gerbe principale. */
export const BURST_COUNT = [0, 14, 26, 70, 120, 200];

/**
 * Effets à jouer pour un niveau.
 * @param {number} tier
 */
export function fxFor(tier) {
	return {
		tease: tier >= 2, // le dos s'illumine avant le retournement
		tremble: tier >= 3, // la carte tremble par à-coups
		suspense: tier >= 4, // écran assombri, vibration, son qui monte
		stars: tier >= 3,
		streaks: tier >= 4,
		rays: tier >= 4,
		rainbow: tier >= 5,
		flash: tier >= 4,
		banner: tier >= 4,
		stamp: tier >= 4,
		shake: tier >= 5 ? 2 : tier >= 4 ? 1 : 0,
		flipMs: FLIP_MS[tier],
		suspenseMs: SUSPENSE_MS[tier],
		burst: BURST_COUNT[tier]
	};
}

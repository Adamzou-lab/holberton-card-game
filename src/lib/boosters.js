// Boosters : calculs sans effet de bord (testés dans boosters.spec.js).
import { dropChances } from './admin.js';

/**
 * Chance de chaque rareté sur une carte d'un booster, d'après les raretés qu'il peut donner.
 * Renvoie une liste vide pour un booster secret (raretés inconnues).
 * @param {{ id: string, name: string, color: string, drop_weight: number }[]} rarities triées
 * @param {string[] | null | undefined} rarityIds raretés présentes dans le booster
 * @param {(rarityId: string) => number} [multiplierOf] événement de taux en cours (1 par défaut)
 * @returns {{ id: string, name: string, color: string, pct: string, boosted: boolean }[]}
 */
export function boosterOdds(rarities, rarityIds, multiplierOf = () => 1) {
	if (!rarityIds?.length) return [];
	const weighted = rarities.map((r) => ({
		...r,
		drop_weight: Number(r.drop_weight) * multiplierOf(r.id)
	}));
	const chances = dropChances(weighted, new Map(rarityIds.map((id) => [id, 1])));
	return rarities
		.filter((r) => chances.get(r.id) != null)
		.map((r) => {
			const pct = chances.get(r.id) ?? 0;
			return {
				id: r.id,
				name: r.name,
				color: r.color,
				pct: pct.toLocaleString('fr-FR', { maximumFractionDigits: pct < 10 ? 1 : 0 }),
				boosted: multiplierOf(r.id) > 1
			};
		});
}

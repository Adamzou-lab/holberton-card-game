// Fonctions de l'administration sans effet de bord (testées dans admin.spec.js).

/** Format des photos de cartes : 63 × 88, comme une vraie carte à jouer. */
export const CARD_RATIO = 63 / 88;
export const PHOTO_WIDTH = 630;
export const PHOTO_HEIGHT = 880;

/**
 * Nom de carte déduit d'un nom de fichier : « marie-dupont_2.jpg » devient « Marie Dupont ».
 * Les numéros de copie sont retirés : « adam2 » et « adam (1) » donnent « Adam ».
 * @param {string} filename
 */
export function nameFromFilename(filename) {
	let name = filename
		.replace(/\.[^.]+$/, '')
		.replace(/\s*\(\d+\)\s*$/, '')
		.replace(/[_\-.]+/g, ' ')
		.trim();
	// Retire les numéros en fin de nom, un par un (« pxl 2024 001 » devient « pxl »).
	let previous;
	do {
		previous = name;
		name = name.replace(/\s*\d+$/, '').trim();
	} while (name !== previous);
	return name
		.split(/\s+/)
		.filter(Boolean)
		.map((w) => w.charAt(0).toLocaleUpperCase('fr') + w.slice(1).toLocaleLowerCase('fr'))
		.join(' ')
		.slice(0, 80);
}

/** Noms d'appareil photo ou de capture, sans prénom (en minuscules, apostrophe droite). */
const GENERIC_NAMES = new Set([
	'img',
	'image',
	'dsc',
	'dscn',
	'pxl',
	'photo',
	'picture',
	'screenshot',
	'capture',
	"capture d'écran",
	'whatsapp image',
	'snapchat'
]);

/** Premiers mots des fichiers d'appareils et d'applications, jamais un prénom. */
const GENERIC_PREFIXES = new Set([
	'img',
	'image',
	'dsc',
	'dscn',
	'pxl',
	'mvimg',
	'photo',
	'picture',
	'screenshot',
	'capture',
	'whatsapp',
	'snapchat',
	'telegram',
	'signal'
]);

/**
 * Vrai si un nom déduit d'un fichier ne donne pas de prénom : vide, nom d'appareil photo, ou chiffres seuls.
 * @param {string} name
 */
export function isGenericPhotoName(name) {
	const clean = name.replace(/’/g, "'").replace(/\s+/g, ' ').trim().toLocaleLowerCase('fr');
	// Les noms datés (« WhatsApp Image 2024 01 01 At ») commencent par le nom de l'application.
	const first = clean.split(' ')[0];
	return (
		clean === '' || /^\d+$/.test(clean) || GENERIC_NAMES.has(clean) || GENERIC_PREFIXES.has(first)
	);
}

/**
 * Identifiant de rareté : « Ultra Légendaire » devient « ultra-legendaire ».
 * @param {string} name
 */
export function slugify(name) {
	return name
		.normalize('NFD')
		.replace(/\p{M}/gu, '')
		.toLowerCase()
		.replace(/[^a-z0-9]+/g, '-')
		.replace(/^-+|-+$/g, '');
}

/**
 * Chance qu'une carte tirée soit de chaque rareté, en %.
 * Comme sur le serveur, seules les raretés qui ont au moins une carte active participent.
 * @param {{ id: string, drop_weight: number }[]} rarities
 * @param {Map<string, number>} activeCounts cartes actives par rareté
 * @returns {Map<string, number | null>} null si la rareté ne peut pas sortir
 */
export function dropChances(rarities, activeCounts) {
	const eligible = rarities.filter((r) => (activeCounts.get(r.id) ?? 0) > 0);
	const total = eligible.reduce((sum, r) => sum + Number(r.drop_weight), 0);
	return new Map(
		rarities.map((r) => [
			r.id,
			total > 0 && (activeCounts.get(r.id) ?? 0) > 0 ? (Number(r.drop_weight) / total) * 100 : null
		])
	);
}

/**
 * Durée Postgres (« 05:00:00 », « 1 day 02:30:00 », « 3 days ») convertie en heures.
 * @param {string | null | undefined} interval
 */
export function intervalToHours(interval) {
	if (!interval) return 0;
	let hours = 0;
	const days = interval.match(/(-?\d+)\s+days?/);
	if (days) hours += Number(days[1]) * 24;
	const time = interval.match(/(-?\d+):(\d{2}):(\d{2}(?:\.\d+)?)/);
	if (time) hours += Number(time[1]) + Number(time[2]) / 60 + Number(time[3]) / 3600;
	return Math.round(hours * 100) / 100;
}

/**
 * Décalage borné pour que la photo couvre toujours entièrement le cadre.
 * @param {{ imgW: number, imgH: number, frameW: number, frameH: number, zoom: number, x: number, y: number }} p
 */
export function clampOffset({ imgW, imgH, frameW, frameH, zoom, x, y }) {
	const scale = Math.max(frameW / imgW, frameH / imgH) * zoom;
	const maxX = Math.max(0, (imgW * scale - frameW) / 2);
	const maxY = Math.max(0, (imgH * scale - frameH) / 2);
	return { x: Math.min(maxX, Math.max(-maxX, x)), y: Math.min(maxY, Math.max(-maxY, y)) };
}

/**
 * Zone de la photo d'origine à copier dans la carte, d'après le zoom et le décalage affichés.
 * @param {{ imgW: number, imgH: number, frameW: number, frameH: number, zoom: number, x: number, y: number }} p
 */
export function cropRect({ imgW, imgH, frameW, frameH, zoom, x, y }) {
	const scale = Math.max(frameW / imgW, frameH / imgH) * zoom;
	const sw = frameW / scale;
	const sh = frameH / scale;
	const sx = Math.min(Math.max(0, imgW / 2 - x / scale - sw / 2), imgW - sw);
	const sy = Math.min(Math.max(0, imgH / 2 - y / scale - sh / 2), imgH - sh);
	return { sx, sy, sw, sh };
}

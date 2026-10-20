import { PHOTO_HEIGHT, PHOTO_WIDTH, cropRect } from './admin.js';

/**
 * Charge une image (URL ou URL d'objet). Échoue pour les formats que le navigateur ne lit pas (HEIC hors Safari).
 * @param {string} src
 * @returns {Promise<HTMLImageElement>}
 */
export function loadImage(src) {
	return new Promise((resolve, reject) => {
		const img = new Image();
		img.onload = () => resolve(img);
		img.onerror = () => reject(new Error('Format de photo non pris en charge par ce navigateur.'));
		img.src = src;
	});
}

/**
 * Dessine la partie choisie de la photo au format carte.
 * @param {HTMLImageElement} img
 * @param {{ frameW: number, frameH: number, zoom: number, x: number, y: number }} crop
 * @param {number} [width]
 * @param {number} [height]
 */
export function renderCrop(img, crop, width = PHOTO_WIDTH, height = PHOTO_HEIGHT) {
	const canvas = document.createElement('canvas');
	canvas.width = width;
	canvas.height = height;
	const ctx = /** @type {CanvasRenderingContext2D} */ (canvas.getContext('2d'));
	ctx.imageSmoothingQuality = 'high';
	// Fond opaque : sans lui, les zones transparentes d'un PNG deviennent noires ou aléatoires en JPEG.
	ctx.fillStyle = '#15141a';
	ctx.fillRect(0, 0, width, height);
	const { sx, sy, sw, sh } = cropRect({ imgW: img.naturalWidth, imgH: img.naturalHeight, ...crop });
	ctx.drawImage(img, sx, sy, sw, sh, 0, 0, width, height);
	return canvas;
}

/**
 * @param {HTMLCanvasElement} canvas
 * @returns {Promise<Blob>}
 */
export function canvasToJpeg(canvas) {
	return new Promise((resolve, reject) =>
		canvas.toBlob(
			(blob) => (blob ? resolve(blob) : reject(new Error("La photo n'a pas pu être préparée."))),
			'image/jpeg',
			0.88
		)
	);
}

/**
 * Recadrage automatique, centré, pour l'import en lot.
 * @param {File} file
 */
export async function autoCropFile(file) {
	const url = URL.createObjectURL(file);
	try {
		const img = await loadImage(url);
		return await canvasToJpeg(renderCrop(img, { frameW: 63, frameH: 88, zoom: 1, x: 0, y: 0 }));
	} finally {
		URL.revokeObjectURL(url);
	}
}

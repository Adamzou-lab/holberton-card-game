<script>
	import { CARD_RATIO, clampOffset } from '#lib/admin.js';
	import { canvasToJpeg, loadImage, renderCrop } from '#lib/photo.js';

	/**
	 * Recadrage d'une photo au format carte : glisser pour déplacer, molette ou curseur pour zoomer.
	 * @type {{ src: string, onpreview?: (url: string) => void, onerror?: (message: string) => void }}
	 */
	let { src, onpreview, onerror } = $props();

	const FRAME_W = 240;
	const FRAME_H = Math.round(FRAME_W / CARD_RATIO);

	let img = $state(/** @type {HTMLImageElement | null} */ (null));
	let zoom = $state(1);
	let x = $state(0);
	let y = $state(0);
	/** @type {{ px: number, py: number, x: number, y: number } | null} */
	let drag = null;

	$effect(() => {
		let cancelled = false;
		img = null;
		loadImage(src)
			.then((loaded) => {
				if (cancelled) return;
				img = loaded;
				zoom = 1;
				x = 0;
				y = 0;
			})
			.catch((e) => onerror?.(e.message));
		return () => {
			cancelled = true;
		};
	});

	const scale = $derived(
		img ? Math.max(FRAME_W / img.naturalWidth, FRAME_H / img.naturalHeight) * zoom : 1
	);

	// Aperçu de la carte, recalculé peu après chaque réglage.
	$effect(() => {
		if (!img) return;
		const crop = { frameW: FRAME_W, frameH: FRAME_H, zoom, x, y };
		const image = img;
		const timer = setTimeout(
			() => onpreview?.(renderCrop(image, crop, 315, 440).toDataURL('image/jpeg', 0.82)),
			120
		);
		return () => clearTimeout(timer);
	});

	function place(/** @type {number} */ nx, /** @type {number} */ ny) {
		if (!img) return;
		const c = clampOffset({
			imgW: img.naturalWidth,
			imgH: img.naturalHeight,
			frameW: FRAME_W,
			frameH: FRAME_H,
			zoom,
			x: nx,
			y: ny
		});
		x = c.x;
		y = c.y;
	}

	function down(/** @type {PointerEvent} */ e) {
		/** @type {HTMLElement} */ (e.currentTarget).setPointerCapture(e.pointerId);
		drag = { px: e.clientX, py: e.clientY, x, y };
	}
	function move(/** @type {PointerEvent} */ e) {
		if (drag) place(drag.x + e.clientX - drag.px, drag.y + e.clientY - drag.py);
	}
	function up() {
		drag = null;
	}
	function wheel(/** @type {WheelEvent} */ e) {
		e.preventDefault();
		zoom = Math.min(4, Math.max(1, zoom - e.deltaY * 0.002));
		place(x, y);
	}

	/** Photo finale au format carte (630 × 880, JPEG). */
	export function exportBlob() {
		if (!img) return Promise.reject(new Error('Aucune photo chargée.'));
		return canvasToJpeg(renderCrop(img, { frameW: FRAME_W, frameH: FRAME_H, zoom, x, y }));
	}
</script>

<div class="cropper">
	<div
		class="frame"
		style:width="{FRAME_W}px"
		style:height="{FRAME_H}px"
		role="presentation"
		onpointerdown={down}
		onpointermove={move}
		onpointerup={up}
		onpointercancel={up}
		onwheel={wheel}
	>
		{#if img}
			<img
				{src}
				alt=""
				draggable="false"
				style:width="{img.naturalWidth * scale}px"
				style:height="{img.naturalHeight * scale}px"
				style:transform="translate(-50%, -50%) translate({x}px, {y}px)"
			/>
		{:else}
			<span class="loading mono">chargement</span>
		{/if}
		<div class="guides"></div>
	</div>
	<label class="zoom mono">
		zoom
		<input type="range" min="1" max="4" step="0.01" bind:value={zoom} oninput={() => place(x, y)} />
	</label>
	<p class="help mono">Glisse la photo pour la cadrer</p>
</div>

<style>
	.cropper {
		display: grid;
		justify-items: center;
		gap: 10px;
	}
	.frame {
		position: relative;
		overflow: hidden;
		border-radius: 14px;
		background: var(--panel2);
		box-shadow:
			0 0 0 1px var(--line2),
			0 10px 30px rgb(0 0 0 / 40%);
		cursor: grab;
		touch-action: none;
		user-select: none;
	}
	.frame:active {
		cursor: grabbing;
	}
	.frame img {
		position: absolute;
		left: 50%;
		top: 50%;
		max-width: none;
		pointer-events: none;
	}
	.guides {
		position: absolute;
		inset: 0;
		pointer-events: none;
		background:
			linear-gradient(90deg, transparent 33%, rgb(255 255 255 / 15%) 33.3%, transparent 33.6%),
			linear-gradient(90deg, transparent 66.4%, rgb(255 255 255 / 15%) 66.6%, transparent 67%),
			linear-gradient(180deg, transparent 33%, rgb(255 255 255 / 15%) 33.3%, transparent 33.6%),
			linear-gradient(180deg, transparent 66.4%, rgb(255 255 255 / 15%) 66.6%, transparent 67%);
	}
	.loading {
		position: absolute;
		inset: 0;
		display: grid;
		place-items: center;
		color: var(--mut);
		font-size: 0.75rem;
	}
	.zoom {
		display: flex;
		align-items: center;
		gap: 10px;
		font-size: 0.72rem;
		text-transform: uppercase;
		color: var(--fg2);
	}
	.zoom input {
		width: 160px;
		accent-color: var(--acc);
	}
	.help {
		margin: 0;
		font-size: 0.68rem;
		color: var(--mut);
	}
</style>

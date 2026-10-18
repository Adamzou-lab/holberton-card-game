<script>
	/**
	 * Booster en satin de la couleur du booster, dessiné en CSS. On l'ouvre en faisant glisser le doigt ou la souris
	 * le long de la ligne de déchirure ; la page peut aussi déclencher l'ouverture.
	 * @type {{
	 *   phase: 'ready' | 'charging' | 'torn',
	 *   disabled?: boolean,
	 *   count?: number,
	 *   name?: string,
	 *   color?: string,
	 *   ontear: () => void
	 * }}
	 */
	let {
		phase,
		disabled = false,
		count = 5,
		name = 'Holberton',
		color = '#e1003c',
		ontear
	} = $props();

	let progress = $state(0);
	let startX = 0;
	let width = 1;
	let dragging = $state(false);

	// Particules fixes (pas d'aléatoire : même rendu à chaque affichage).
	const particles = [
		{ x: -14, y: 18, s: 7, d: 0, t: 7, k: 'px', c: '#f5c518', front: false },
		{ x: 108, y: 12, s: 6, d: 1.4, t: 8, k: 'px', c: 'var(--pk)', front: true },
		{ x: 104, y: 46, s: 0, d: 2.2, t: 9, k: '</>', c: '#f5c518', front: false },
		{ x: -18, y: 58, s: 0, d: 0.6, t: 8.5, k: '{ }', c: '#ffffff', front: true },
		{ x: 96, y: 82, s: 8, d: 3.1, t: 7.5, k: 'px', c: '#f5c518', front: true },
		{ x: -8, y: 88, s: 5, d: 4, t: 9.5, k: 'px', c: '#ffffff', front: false },
		{ x: 18, y: -6, s: 5, d: 2.6, t: 8, k: 'px', c: 'var(--pk)', front: false },
		{ x: 78, y: -4, s: 0, d: 5, t: 10, k: ';', c: '#ffffff', front: false },
		{ x: 112, y: 66, s: 4, d: 0.3, t: 6.5, k: 'px', c: '#ffffff', front: false },
		{ x: -20, y: 36, s: 4, d: 3.7, t: 7, k: 'px', c: 'var(--pk)', front: false },
		{ x: 60, y: 104, s: 6, d: 1.9, t: 8.5, k: 'px', c: '#f5c518', front: true },
		{ x: 30, y: 100, s: 0, d: 4.6, t: 9, k: '</>', c: 'var(--pk)', front: false }
	];

	// Bord déchiré en dents de scie, pour la languette qui s'envole.
	const teeth = 18;
	const zigzag = Array.from({ length: teeth + 1 }, (_, i) => {
		const x = (i / teeth) * 100;
		return `${x.toFixed(2)}% ${i % 2 ? 100 : 82}%`;
	});
	const capClip = `polygon(0 0, 100% 0, ${zigzag.reverse().join(', ')})`;

	function down(/** @type {PointerEvent} */ e) {
		if (disabled || phase !== 'ready') return;
		const zone = /** @type {HTMLElement} */ (e.currentTarget);
		zone.setPointerCapture(e.pointerId);
		startX = e.clientX;
		width = zone.getBoundingClientRect().width;
		dragging = true;
	}

	function move(/** @type {PointerEvent} */ e) {
		if (!dragging) return;
		progress = Math.min(1, Math.max(0, (e.clientX - startX) / (width * 0.75)));
		if (progress >= 1) {
			dragging = false;
			ontear();
		}
	}

	function up() {
		if (!dragging) return;
		dragging = false;
		if (progress < 1) progress = 0;
	}
</script>

<div
	class="wrap"
	class:charging={phase === 'charging'}
	class:torn={phase === 'torn'}
	class:disabled
	style:--p={progress}
	style:--pk={color}
>
	{#each particles as p, i (i)}
		<span
			class="particle"
			class:front={p.front}
			class:glyph={p.k !== 'px'}
			style:left="{p.x}%"
			style:top="{p.y}%"
			style:--s="{p.s}px"
			style:--c={p.c}
			style:animation-delay="-{p.d}s"
			style:animation-duration="{p.t}s">{p.k === 'px' ? '' : p.k}</span
		>
	{/each}

	<div class="pack">
		<!-- Languette du haut : elle part au moment de la déchirure -->
		<div class="cap" style:clip-path={phase === 'torn' ? capClip : undefined}>
			<div class="crimp"></div>
			<div class="brand">
				<span class="brand-mark"><span class="seahorse"></span></span>
				<span class="brand-name">Holberton</span>
			</div>
		</div>

		<div
			class="tear-zone"
			role="presentation"
			onpointerdown={down}
			onpointermove={move}
			onpointerup={up}
			onpointercancel={up}
		>
			<div class="tear-line"></div>
			<div class="tear-dot"></div>
			<div class="tear-progress"></div>
		</div>

		<div class="body">
			<div class="medallion">
				<span class="ring"></span>
				<span class="seahorse foil"></span>
			</div>
			<div class="title">{name}</div>
			<div class="subtitle">Holberton's Card Game</div>
			<div class="count">{count} cartes</div>
			<div class="crimp bottom"></div>
		</div>

		<div class="sheen"></div>
		<div class="rim"></div>
	</div>
	<div class="floor"></div>
</div>

<style>
	.wrap {
		position: relative;
		width: min(250px, 62vw);
		aspect-ratio: 5 / 8;
		margin: 0 auto;
		user-select: none;
		animation: float 3.4s ease-in-out infinite;
		transition: transform 0.9s cubic-bezier(0.2, 0.8, 0.2, 1);
	}
	.wrap.disabled {
		animation: none;
		filter: saturate(0.35) brightness(0.6);
	}
	.wrap.charging {
		animation: none;
		transform: scale(1.08) translateY(-3%);
	}
	.wrap.torn {
		animation: none;
		transform: scale(1.08) translateY(-3%);
	}

	.pack {
		position: absolute;
		inset: 0;
		border-radius: 14px;
		filter: drop-shadow(0 30px 40px rgb(0 0 0 / 55%));
	}
	.charging .pack {
		animation: tremble 0.07s linear infinite;
	}

	/* Satin de la couleur du booster : reflets larges et doux, trame fine de tissu */
	.cap,
	.body {
		position: absolute;
		left: 0;
		right: 0;
		background:
			repeating-linear-gradient(45deg, rgb(255 255 255 / 3%) 0 1px, transparent 1px 3px),
			linear-gradient(100deg, transparent 18%, rgb(255 255 255 / 16%) 32%, transparent 46%),
			linear-gradient(80deg, transparent 55%, rgb(255 255 255 / 9%) 68%, transparent 80%),
			linear-gradient(
				165deg,
				color-mix(in srgb, var(--pk) 62%, #fff) 0%,
				var(--pk) 34%,
				color-mix(in srgb, var(--pk) 78%, #000) 66%,
				color-mix(in srgb, var(--pk) 48%, #000) 100%
			);
		box-shadow: inset 0 0 40px
			color-mix(in srgb, color-mix(in srgb, var(--pk) 30%, #000) 45%, transparent);
	}
	.cap {
		top: 0;
		height: 17%;
		border-radius: 14px 14px 0 0;
		transform-origin: 10% 100%;
		transition:
			transform 0.75s cubic-bezier(0.3, 1.3, 0.5, 1),
			opacity 0.75s ease-in;
		transform: rotate(calc(var(--p) * -5deg)) translateY(calc(var(--p) * -4px));
		display: grid;
		align-content: end;
		padding-bottom: 9%;
		z-index: 1;
	}
	.torn .cap {
		transform: translate(46%, -190%) rotate(-24deg);
		opacity: 0;
	}
	.brand {
		display: flex;
		align-items: center;
		justify-content: center;
		gap: 7px;
		padding: 0 14%;
		color: rgb(255 238 214 / 92%);
	}
	.brand::before,
	.brand::after {
		content: '';
		flex: 1;
		height: 1px;
		background: linear-gradient(90deg, transparent, rgb(245 197 24 / 70%));
	}
	.brand::after {
		background: linear-gradient(90deg, rgb(245 197 24 / 70%), transparent);
	}
	.brand-mark {
		display: grid;
		place-items: center;
		width: 16px;
		height: 16px;
		border-radius: 5px;
		background: rgb(255 238 214 / 92%);
		color: color-mix(in srgb, var(--pk) 78%, #000);
	}
	.brand-mark .seahorse {
		height: 12px;
	}
	.brand-name {
		font-family: var(--disp);
		font-weight: 800;
		font-size: 0.78rem;
		letter-spacing: 0.32em;
		text-transform: uppercase;
	}

	.body {
		top: 17%;
		bottom: 0;
		border-radius: 0 0 14px 14px;
		display: grid;
		grid-template-rows: 1fr auto auto auto;
		justify-items: center;
		gap: 8px;
		padding: 6% 10% 15%;
		transition:
			transform 0.8s cubic-bezier(0.5, 0, 0.75, 0) 0.2s,
			opacity 0.8s ease-in 0.2s;
	}
	.torn .body {
		transform: translateY(70%) scale(0.96);
		opacity: 0;
	}

	.crimp {
		position: absolute;
		left: 0;
		right: 0;
		top: 0;
		height: 11px;
		border-radius: 14px 14px 0 0;
		background:
			repeating-linear-gradient(90deg, rgb(0 0 0 / 22%) 0 2px, rgb(255 255 255 / 16%) 2px 4px),
			linear-gradient(180deg, rgb(255 255 255 / 10%), transparent);
	}
	.crimp.bottom {
		top: auto;
		bottom: 0;
		border-radius: 0 0 14px 14px;
	}

	/* Médaillon : disque sombre, anneau or et teinte du booster, hippocampe doré */
	.medallion {
		position: relative;
		align-self: center;
		width: 64%;
		aspect-ratio: 1;
		border-radius: 50%;
		display: grid;
		place-items: center;
		background: radial-gradient(circle at 40% 35%, #2a2733, #15141a 70%);
		box-shadow:
			0 0 0 3px #f5c518,
			0 0 0 6px color-mix(in srgb, var(--pk) 58%, #000),
			0 0 0 7px rgb(245 197 24 / 55%),
			0 12px 26px color-mix(in srgb, color-mix(in srgb, var(--pk) 30%, #000) 55%, transparent),
			inset 0 0 18px rgb(0 0 0 / 60%);
	}
	.ring {
		position: absolute;
		inset: 7%;
		border-radius: 50%;
		border: 1px solid rgb(245 197 24 / 40%);
	}
	.seahorse.foil {
		height: 70%;
		background:
			linear-gradient(120deg, transparent 35%, rgb(255 255 255 / 85%) 48%, transparent 60%) 0 0 /
				250% 100%,
			linear-gradient(160deg, #fff4c2, #f5c518 35%, #b8860b 62%, #ffe27a 88%);
		filter: drop-shadow(0 3px 6px rgb(0 0 0 / 50%));
		animation: foil 4s ease-in-out infinite;
	}

	.title {
		font-family: var(--disp);
		font-weight: 800;
		font-size: 1.45rem;
		letter-spacing: -0.01em;
		color: #fff4e6;
		text-shadow: 0 2px 10px
			color-mix(in srgb, color-mix(in srgb, var(--pk) 30%, #000) 60%, transparent);
	}
	.subtitle {
		padding: 3px 10px;
		border-radius: var(--r-pill);
		border: 1px solid rgb(255 238 214 / 45%);
		font-family: var(--mono);
		font-size: 0.6rem;
		letter-spacing: 0.04em;
		color: rgb(255 238 214 / 85%);
	}
	.count {
		margin-top: 2px;
		padding: 5px 12px;
		border-radius: var(--r-pill);
		background: rgb(14 13 18 / 70%);
		font-family: var(--mono);
		font-size: 0.68rem;
		font-weight: 700;
		color: #fff4e6;
	}

	/* Ligne de déchirure et point lumineux qui la parcourt */
	.tear-zone {
		position: absolute;
		left: -10%;
		right: -10%;
		top: 10.5%;
		height: 13%;
		z-index: 3;
		cursor: grab;
		touch-action: none;
	}
	.disabled .tear-zone,
	.torn .tear-zone,
	.charging .tear-zone {
		pointer-events: none;
	}
	.tear-line {
		position: absolute;
		left: 9%;
		right: 9%;
		top: 50%;
		border-top: 1.5px dashed rgb(255 238 214 / 55%);
	}
	.tear-dot {
		position: absolute;
		top: calc(50% - 4px);
		left: 9%;
		width: 8px;
		height: 8px;
		border-radius: 50%;
		background: #fff;
		box-shadow:
			0 0 10px 3px rgb(255 255 255 / 85%),
			0 0 22px 6px rgb(245 197 24 / 55%);
		animation: dot 2.4s ease-in-out infinite;
	}
	.disabled .tear-dot,
	.charging .tear-dot,
	.torn .tear-dot,
	.torn .tear-line,
	.torn .tear-progress {
		display: none;
	}
	.tear-progress {
		position: absolute;
		left: 9%;
		top: calc(50% - 1.5px);
		height: 3px;
		width: calc(82% * var(--p));
		border-radius: 2px;
		background: #fff;
		box-shadow:
			0 0 12px #fff,
			0 0 26px var(--gold);
	}

	.sheen {
		position: absolute;
		inset: 0;
		pointer-events: none;
		border-radius: 14px;
		background: linear-gradient(
			105deg,
			transparent 38%,
			rgb(255 255 255 / 22%) 50%,
			transparent 62%
		);
		background-size: 260% 100%;
		mix-blend-mode: soft-light;
		animation: sheen 5s ease-in-out infinite;
	}
	.torn .sheen {
		display: none;
	}

	/* Lumière sur les bords pendant la montée en tension */
	.rim {
		position: absolute;
		inset: 0;
		border-radius: 14px;
		pointer-events: none;
		opacity: 0;
		box-shadow:
			0 0 0 2px rgb(255 236 180 / 90%),
			0 0 30px 8px rgb(245 197 24 / 65%),
			0 0 80px 20px color-mix(in srgb, var(--pk) 35%, transparent);
		transition: opacity 0.9s ease-in;
	}
	.charging .rim {
		opacity: 1;
	}
	.torn .rim {
		opacity: 0;
		transition-duration: 0.3s;
	}

	.floor {
		position: absolute;
		left: 10%;
		right: 10%;
		bottom: -9%;
		height: 6%;
		border-radius: 50%;
		background: radial-gradient(closest-side, rgb(0 0 0 / 55%), transparent);
		animation: floor 3.4s ease-in-out infinite;
	}
	.charging .floor,
	.torn .floor {
		animation: none;
	}

	.particle {
		position: absolute;
		width: var(--s);
		height: var(--s);
		background: var(--c);
		box-shadow: 0 0 8px var(--c);
		opacity: 0;
		z-index: 0;
		animation: drift linear infinite;
		pointer-events: none;
	}
	.particle.front {
		z-index: 4;
	}
	.particle.glyph {
		width: auto;
		height: auto;
		background: none;
		box-shadow: none;
		font-family: var(--mono);
		font-weight: 700;
		font-size: 0.8rem;
		color: var(--c);
		text-shadow: 0 0 8px var(--c);
	}
	.disabled .particle {
		display: none;
	}
	.torn .particle {
		animation-duration: 1.2s !important;
	}

	@keyframes float {
		50% {
			transform: translateY(-10px) rotate(-0.8deg);
		}
	}
	@keyframes floor {
		50% {
			transform: scale(0.88);
			opacity: 0.7;
		}
	}
	@keyframes tremble {
		25% {
			transform: translate(-2px, 1px) rotate(-0.6deg);
		}
		75% {
			transform: translate(2px, -1px) rotate(0.6deg);
		}
	}
	@keyframes dot {
		0% {
			left: 9%;
			opacity: 0;
		}
		15%,
		80% {
			opacity: 1;
		}
		100% {
			left: 91%;
			opacity: 0;
		}
	}
	@keyframes sheen {
		from {
			background-position: 160% 0;
		}
		to {
			background-position: -60% 0;
		}
	}
	@keyframes foil {
		from {
			background-position:
				150% 0,
				0 0;
		}
		to {
			background-position:
				-60% 0,
				0 0;
		}
	}
	@keyframes drift {
		0% {
			opacity: 0;
			transform: translate(0, 12px) rotate(0deg);
		}
		20%,
		70% {
			opacity: 0.9;
		}
		100% {
			opacity: 0;
			transform: translate(10px, -46px) rotate(140deg);
		}
	}

	@media (prefers-reduced-motion: reduce) {
		.wrap,
		.pack,
		.tear-dot,
		.sheen,
		.seahorse.foil,
		.floor,
		.particle {
			animation: none !important;
		}
		.particle {
			opacity: 0.6;
		}
	}
</style>

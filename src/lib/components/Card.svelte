<script>
	import { Spring, prefersReducedMotion } from 'svelte/motion';
	import { boosterOf, game, isTopRarity, rarityLevel, rarityOf } from '#lib/game.svelte.js';
	import { initials } from '#lib/format.js';

	/**
	 * @type {{
	 *   card: {
	 *     name: string, title?: string | null, subtitle?: string | null, rarity_id: string,
	 *     booster_id?: string | null,
	 *     image_url?: string | null,
	 *     stat_1?: number | null, stat_2?: number | null
	 *   },
	 *   faceDown?: boolean, interactive?: boolean, size?: 'xs' | 'sm' | 'md' | 'lg',
	 *   glow?: boolean, aura?: boolean, flipMs?: number, onclick?: () => void
	 * }}
	 */
	let {
		card,
		faceDown = false,
		interactive = true,
		size = 'md',
		glow = false,
		aura = false,
		flipMs = 750,
		onclick
	} = $props();

	const rest = { x: 0, y: 0, mx: 50, my: 50, o: 0 };
	const tilt = new Spring(rest, { stiffness: 0.09, damping: 0.3 });

	/** @type {HTMLElement | undefined} */
	let el = $state();

	const rarity = $derived(rarityOf(card.rarity_id));
	const level = $derived(rarityLevel(card.rarity_id));
	const top = $derived(isTopRarity(card.rarity_id));
	const letter = $derived((rarity?.name ?? '?').charAt(0).toUpperCase());
	const hasStats = $derived(card.stat_1 != null || card.stat_2 != null);
	/** Image qui n'a pas pu se charger : on affiche les initiales à la place. */
	let brokenUrl = $state(/** @type {string | null} */ (null));
	/** Symbole de série : le booster d'où vient la carte. */
	const set = $derived(boosterOf(card.booster_id));

	function move(/** @type {PointerEvent} */ e) {
		if (!interactive || faceDown || prefersReducedMotion.current || !el) return;
		const r = el.getBoundingClientRect();
		const px = Math.min(1, Math.max(0, (e.clientX - r.left) / r.width));
		const py = Math.min(1, Math.max(0, (e.clientY - r.top) / r.height));
		tilt.target = { x: (0.5 - py) * 22, y: (px - 0.5) * 22, mx: px * 100, my: py * 100, o: 1 };
	}

	function leave() {
		tilt.target = rest;
	}
</script>

<svelte:element
	this={onclick ? 'button' : 'div'}
	type={onclick ? 'button' : undefined}
	role={onclick ? undefined : 'img'}
	bind:this={el}
	class="card {size}"
	class:glow
	class:aura={aura && level > 0}
	class:face-down={faceDown}
	style:--rc={rarity?.color ?? '#b5b1bb'}
	style:--level={level}
	style:--flip-ms="{flipMs}ms"
	style:--rx="{tilt.current.x}deg"
	style:--ry="{tilt.current.y}deg"
	style:--mx="{tilt.current.mx}%"
	style:--my="{tilt.current.my}%"
	style:--o={tilt.current.o}
	onpointermove={move}
	onpointerleave={leave}
	{onclick}
	aria-label={faceDown
		? 'Carte face cachée'
		: `${card.name}${card.title ? `, ${card.title}` : ''}, ${rarity?.name ?? ''}`}
>
	<div class="flipper">
		<div class="tilt">
			<!-- Recto : photo pleine carte, nom en haut, rareté en bas -->
			<div class="face front">
				<div class="art">
					{#if card.image_url && brokenUrl !== card.image_url}
						<img
							src={card.image_url}
							alt=""
							draggable="false"
							onerror={() => (brokenUrl = card.image_url ?? null)}
						/>
					{:else}
						<span class="seahorse ghost-mark"></span>
						<span class="initials">{initials(card.name)}</span>
					{/if}
				</div>
				<div class="shade"></div>
				<div class="head">
					<div class="names">
						<strong>{card.name}</strong>
						{#if card.title}<em class="title">{card.title}</em>{/if}
					</div>
					<span class="badge" title={rarity?.name}>{letter}</span>
				</div>
				<div class="foot">
					<div class="sub-row">
						<span class="sub">{card.subtitle ?? ''}</span>
						{#if set}
							<span class="set" style:--sc={set.color} title="Booster {set.name}"
								>{set.name.charAt(0)}</span
							>
						{/if}
					</div>
					{#if hasStats}
						<div class="stats">
							<span>{game.statLabels[0]} <b>{card.stat_1 ?? '?'}</b></span>
							<span>{game.statLabels[1]} <b>{card.stat_2 ?? '?'}</b></span>
						</div>
					{:else}
						<span class="rar">{rarity?.name ?? ''}</span>
					{/if}
				</div>
				{#if level > 0}<div class="holo"></div>{/if}
				{#if top}<div class="sparkle"></div>{/if}
				<div class="glare"></div>
				<div class="frame"></div>
			</div>

			<!-- Verso : sombre et ouvragé, médaillon hippocampe -->
			<div class="face back">
				<div class="b-frame">
					<i class="orn tl"></i><i class="orn tr"></i><i class="orn bl"></i><i class="orn br"></i>
				</div>
				<div class="b-medal"><span class="seahorse"></span></div>
				<div class="b-word">Holberton</div>
				<div class="b-sub">Card Game · Saison 1</div>
			</div>
		</div>
	</div>
</svelte:element>

<style>
	.card {
		--w: 220px;
		--frame: #d9a441;
		width: var(--w);
		aspect-ratio: 63 / 88;
		perspective: 900px;
		display: block;
		padding: 0;
		border: 0;
		background: none;
		color: inherit;
		font: inherit;
		text-align: left;
		touch-action: manipulation;
	}
	button.card {
		cursor: pointer;
	}
	.card.xs {
		--w: 96px;
	}
	.card.sm {
		--w: 150px;
	}
	.card.lg {
		--w: min(300px, 70vw);
	}

	.flipper,
	.tilt {
		position: relative;
		width: 100%;
		height: 100%;
		transform-style: preserve-3d;
	}
	.flipper {
		transition: transform var(--flip-ms, 0.75s) cubic-bezier(0.2, 0.9, 0.25, 1.05);
	}
	.face-down .flipper {
		transform: rotateY(180deg);
	}
	.tilt {
		transform: rotateX(var(--rx)) rotateY(var(--ry));
	}

	.face {
		position: absolute;
		inset: 0;
		border-radius: calc(var(--w) * 0.06);
		overflow: hidden;
		backface-visibility: hidden;
		-webkit-backface-visibility: hidden;
		box-shadow:
			0 12px 32px rgb(0 0 0 / 50%),
			0 0 0 1px rgb(255 255 255 / 6%);
	}

	/* ---------- Recto ---------- */
	.front {
		background: #15141a;
	}
	.art {
		position: absolute;
		inset: 0;
		display: grid;
		place-items: center;
		background:
			radial-gradient(circle at 30% 22%, color-mix(in srgb, var(--rc) 55%, #fff), transparent 50%),
			radial-gradient(circle at 70% 85%, color-mix(in srgb, var(--rc) 65%, #000), #0e0d12 80%);
	}
	.art img {
		position: absolute;
		inset: 0;
		width: 100%;
		height: 100%;
		object-fit: cover;
	}
	.ghost-mark {
		position: absolute;
		height: 82%;
		color: rgb(255 255 255 / 7%);
		transform: rotate(-8deg);
	}
	.initials {
		position: relative;
		margin-top: -6%;
		font-family: var(--disp, sans-serif);
		font-size: calc(var(--w) * 0.3);
		font-weight: 800;
		letter-spacing: -0.04em;
		color: rgb(255 255 255 / 88%);
		text-shadow: 0 4px 18px rgb(0 0 0 / 45%);
	}
	.shade {
		position: absolute;
		inset: 0;
		background: linear-gradient(
			180deg,
			rgb(14 13 18 / 85%) 0%,
			transparent 20%,
			transparent 62%,
			rgb(14 13 18 / 94%) 100%
		);
	}
	.head {
		position: absolute;
		top: 0;
		left: 0;
		right: 0;
		display: flex;
		align-items: flex-start;
		justify-content: space-between;
		gap: 6px;
		padding: 6.5% 7%;
	}
	.names {
		display: grid;
		min-width: 0;
	}
	.title {
		font-style: normal;
		font-weight: 700;
		font-size: calc(var(--w) * 0.048);
		line-height: 1.2;
		color: color-mix(in srgb, var(--rc) 70%, #fff);
		text-shadow: 0 1px 6px rgb(0 0 0 / 60%);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.head strong {
		font-family: var(--disp, sans-serif);
		font-weight: 800;
		font-size: calc(var(--w) * 0.075);
		letter-spacing: -0.01em;
		line-height: 1.1;
		color: #fff;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.badge {
		flex: none;
		width: calc(var(--w) * 0.11);
		height: calc(var(--w) * 0.11);
		display: grid;
		place-items: center;
		border-radius: 50%;
		font-family: var(--disp, sans-serif);
		font-weight: 800;
		font-size: calc(var(--w) * 0.055);
		color: #fff;
		background: color-mix(in srgb, var(--rc) 35%, #15141a);
		box-shadow:
			0 0 0 calc(var(--w) * 0.008) var(--rc),
			0 0 calc(var(--w) * 0.04) color-mix(in srgb, var(--rc) 60%, transparent);
	}
	.foot {
		position: absolute;
		left: 0;
		right: 0;
		bottom: 0;
		display: grid;
		gap: 2px;
		padding: 6% 7% 7%;
	}
	.sub {
		font-size: calc(var(--w) * 0.05);
		color: rgb(237 234 228 / 80%);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.sub-row {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 6px;
		min-height: calc(var(--w) * 0.07);
	}
	.set {
		flex: none;
		width: calc(var(--w) * 0.07);
		height: calc(var(--w) * 0.07);
		display: grid;
		place-items: center;
		border-radius: calc(var(--w) * 0.018);
		background: var(--sc);
		color: #fff;
		font-family: var(--disp, sans-serif);
		font-weight: 800;
		font-size: calc(var(--w) * 0.045);
		line-height: 1;
		box-shadow:
			0 0 0 calc(var(--w) * 0.006) rgb(255 255 255 / 70%),
			0 0 calc(var(--w) * 0.03) color-mix(in srgb, var(--sc) 70%, transparent);
	}
	.rar {
		font-family: var(--mono, monospace);
		font-weight: 700;
		font-size: calc(var(--w) * 0.042);
		letter-spacing: 0.08em;
		text-transform: uppercase;
		color: color-mix(in srgb, var(--rc) 80%, #fff);
	}
	.stats {
		display: flex;
		justify-content: space-between;
		margin-top: calc(var(--w) * 0.02);
		padding-top: calc(var(--w) * 0.025);
		border-top: 1px solid color-mix(in srgb, var(--rc) 40%, transparent);
		font-family: var(--mono, monospace);
		font-size: calc(var(--w) * 0.042);
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: rgb(237 234 228 / 70%);
	}
	.stats b {
		color: #fff;
		font-weight: 700;
	}
	.frame {
		position: absolute;
		inset: 0;
		border-radius: inherit;
		pointer-events: none;
		box-shadow:
			inset 0 0 0 calc(var(--w) * 0.012) var(--rc),
			inset 0 0 0 calc(var(--w) * 0.022) rgb(14 13 18 / 55%);
	}

	/* Reflet qui suit le pointeur */
	.glare {
		position: absolute;
		inset: 0;
		pointer-events: none;
		background: radial-gradient(
			circle at var(--mx) var(--my),
			rgb(255 255 255 / 50%),
			rgb(255 255 255 / 10%) 30%,
			transparent 55%
		);
		mix-blend-mode: overlay;
		opacity: var(--o);
	}

	/* Effet holographique : plus intense avec la rareté */
	.holo {
		position: absolute;
		inset: 0;
		pointer-events: none;
		background: repeating-linear-gradient(
			115deg,
			hsl(0 100% 72%) 0%,
			hsl(55 100% 70%) 5%,
			hsl(140 100% 68%) 10%,
			hsl(195 100% 68%) 15%,
			hsl(270 100% 74%) 20%,
			hsl(0 100% 72%) 25%
		);
		background-size: 400% 400%;
		background-position: var(--mx) var(--my);
		mix-blend-mode: color-dodge;
		opacity: calc(0.05 * var(--level) + var(--o) * (0.1 + 0.09 * var(--level)));
	}

	/* Paillettes réservées à la rareté la plus haute */
	.sparkle {
		position: absolute;
		inset: 0;
		pointer-events: none;
		background-image:
			radial-gradient(circle, #fff 0 1px, transparent 1.6px),
			radial-gradient(circle, #fff 0 0.8px, transparent 1.3px);
		background-size:
			23px 23px,
			13px 13px;
		background-position:
			0 0,
			7px 9px;
		mix-blend-mode: screen;
		mask-image: radial-gradient(circle at var(--mx) var(--my), #000 0%, transparent 60%);
		opacity: calc(0.35 + var(--o) * 0.65);
		animation: twinkle 2.2s ease-in-out infinite alternate;
	}
	@keyframes twinkle {
		to {
			background-position:
				4px 3px,
				11px 5px;
			filter: brightness(1.6);
		}
	}

	/* ---------- Verso ---------- */
	.back {
		transform: rotateY(180deg);
		display: grid;
		place-content: center;
		justify-items: center;
		gap: calc(var(--w) * 0.045);
		background:
			url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='48' height='48'%3E%3Cg fill='none' stroke='%23d9a441' stroke-opacity='0.14'%3E%3Cpath d='M0 24h14l6-6h12M24 48V36l6-6h18M8 0v8l6 6'/%3E%3Ccircle cx='32' cy='18' r='2'/%3E%3Ccircle cx='30' cy='30' r='1.5'/%3E%3C/g%3E%3C/svg%3E"),
			radial-gradient(circle at 50% 42%, #2b2230, #17161d 58%, #0e0d12);
		background-size:
			calc(var(--w) * 0.2) calc(var(--w) * 0.2),
			auto;
	}
	.b-frame {
		position: absolute;
		inset: 4.5%;
		border-radius: calc(var(--w) * 0.035);
		border: 1px solid color-mix(in srgb, var(--frame) 75%, transparent);
		box-shadow:
			inset 0 0 0 calc(var(--w) * 0.014) rgb(14 13 18 / 85%),
			inset 0 0 0 calc(var(--w) * 0.018) color-mix(in srgb, var(--frame) 35%, transparent);
		transition:
			border-color 0.5s,
			box-shadow 0.5s;
	}
	.orn {
		position: absolute;
		width: calc(var(--w) * 0.035);
		height: calc(var(--w) * 0.035);
		background: var(--frame);
		transform: rotate(45deg);
		box-shadow: 0 0 6px color-mix(in srgb, var(--frame) 60%, transparent);
	}
	.orn.tl {
		top: calc(var(--w) * -0.018);
		left: calc(var(--w) * -0.018);
	}
	.orn.tr {
		top: calc(var(--w) * -0.018);
		right: calc(var(--w) * -0.018);
	}
	.orn.bl {
		bottom: calc(var(--w) * -0.018);
		left: calc(var(--w) * -0.018);
	}
	.orn.br {
		bottom: calc(var(--w) * -0.018);
		right: calc(var(--w) * -0.018);
	}
	.b-medal {
		width: calc(var(--w) * 0.42);
		aspect-ratio: 1;
		display: grid;
		place-items: center;
		border-radius: 50%;
		background: radial-gradient(circle at 40% 35%, #ff3d6a, #e1003c 45%, #840124);
		color: #fff4e6;
		box-shadow:
			0 0 0 calc(var(--w) * 0.012) var(--frame),
			0 0 0 calc(var(--w) * 0.024) #15141a,
			0 0 0 calc(var(--w) * 0.03) color-mix(in srgb, var(--frame) 55%, transparent),
			0 10px 24px rgb(0 0 0 / 50%);
	}
	.b-medal .seahorse {
		height: 66%;
		filter: drop-shadow(0 2px 4px rgb(60 0 15 / 60%));
	}
	.b-word {
		padding: calc(var(--w) * 0.02) calc(var(--w) * 0.04);
		border-top: 1px solid color-mix(in srgb, var(--frame) 45%, transparent);
		border-bottom: 1px solid color-mix(in srgb, var(--frame) 45%, transparent);
		font-family: var(--disp, sans-serif);
		font-weight: 800;
		font-size: calc(var(--w) * 0.07);
		letter-spacing: 0.32em;
		text-indent: 0.32em;
		text-transform: uppercase;
		color: #f3dfb6;
	}
	.b-sub {
		font-family: var(--mono, monospace);
		font-size: calc(var(--w) * 0.032);
		letter-spacing: 0.22em;
		text-transform: uppercase;
		color: color-mix(in srgb, var(--frame) 70%, #fff);
	}

	/* Avant la révélation : le dos prend la couleur de la rareté */
	.glow {
		--frame: var(--rc);
		filter: drop-shadow(0 0 calc(10px + var(--level) * 8px) var(--rc));
		animation: tease 1.1s ease-in-out infinite alternate;
	}
	@keyframes tease {
		to {
			filter: drop-shadow(0 0 calc(18px + var(--level) * 12px) var(--rc));
		}
	}
	/* Après la révélation : halo fixe pour les raretés au-dessus de commune */
	.aura {
		filter: drop-shadow(
			0 0 calc(8px + var(--level) * 6px) color-mix(in srgb, var(--rc) 80%, transparent)
		);
	}

	@media (prefers-reduced-motion: reduce) {
		.flipper {
			transition-duration: 0.01s;
		}
		.sparkle,
		.glow {
			animation: none;
		}
	}
</style>

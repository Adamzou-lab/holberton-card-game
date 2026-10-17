<script>
	import { fade, fly, scale } from 'svelte/transition';
	import { cubicOut } from 'svelte/easing';
	import BoosterPack from '#lib/components/BoosterPack.svelte';
	import Card from '#lib/components/Card.svelte';
	import { useServerClock } from '#lib/clock.svelte.js';
	import { formatCountdown, initials, sortForReveal } from '#lib/format.js';
	import { game, openBooster, rarityLevel, rarityOf, withImageUrls } from '#lib/game.svelte.js';
	import { isMuted, setMuted, sfx } from '#lib/sfx.js';

	/** @typedef {'ready' | 'charging' | 'torn' | 'reveal' | 'summary'} Phase */

	const AMBIENT = '#e1003c';
	const clock = useServerClock();

	/** @type {Phase} */
	let phase = $state('ready');
	/** @type {any[]} */
	let cards = $state([]);
	let index = $state(0);
	let flipped = $state(false);
	let flash = $state(false);
	let error = $state('');
	let muted = $state(isMuted());

	const remaining = $derived(game.nextBoosterAt - clock.now);
	const locked = $derived(remaining > 0);
	const current = $derived(cards[index]);
	const currentLevel = $derived(current ? rarityLevel(current.rarity_id) : 0);

	// Chance d'obtenir la rareté la plus haute sur une carte.
	const topOdds = $derived.by(() => {
		const total = game.rarities.reduce((sum, r) => sum + Number(r.drop_weight), 0);
		const top = game.rarities.at(-1);
		if (!top || !total) return null;
		const pct = (Number(top.drop_weight) / total) * 100;
		return { name: top.name, pct: pct < 10 ? pct.toFixed(1) : Math.round(pct).toString() };
	});

	// Couleur d'ambiance de la scène : celle de la rareté dès qu'elle dépasse commune.
	const ambient = $derived.by(() => {
		if (phase === 'reveal' && current && currentLevel > 0) {
			return rarityOf(current.rarity_id)?.color ?? AMBIENT;
		}
		if (phase === 'summary' && fan.length) {
			const best = fan.find((f) => f.d === 0)?.card;
			if (best && rarityLevel(best.rarity_id) > 0)
				return rarityOf(best.rarity_id)?.color ?? AMBIENT;
		}
		return AMBIENT;
	});

	// Éventail du récapitulatif : la meilleure carte au centre, les autres alternées autour.
	const fan = $derived.by(() => {
		const ranked = cards
			.map((card, i) => ({ card, i, rank: rarityLevel(card.rarity_id) }))
			.sort((a, b) => b.rank - a.rank || a.i - b.i);
		return ranked
			.map((r, k) => ({ card: r.card, d: Math.ceil(k / 2) * (k % 2 ? 1 : -1) }))
			.sort((a, b) => a.d - b.d);
	});

	const wait = (/** @type {number} */ ms) => new Promise((resolve) => setTimeout(resolve, ms));

	async function tear() {
		if (phase !== 'ready' || locked) return;
		error = '';
		phase = 'charging';
		sfx.charge();
		try {
			// La montée en tension dure au moins 1,1 s, même si le serveur répond plus vite.
			const [drawn] = await Promise.all([openBooster(), wait(1100)]);
			cards = await withImageUrls(sortForReveal(drawn, game.rarities));
		} catch (e) {
			phase = 'ready';
			const hint = /** @type {any} */ (e)?.hint;
			error =
				hint === 'cooldown'
					? "Ton prochain booster n'est pas encore prêt."
					: hint === 'empty_catalog'
						? "Aucune carte n'est encore disponible."
						: "Le booster n'a pas pu être ouvert. Réessaie dans un instant.";
			return;
		}
		sfx.tear();
		phase = 'torn';
		flash = true;
		await wait(260);
		flash = false;
		await wait(700);
		index = 0;
		flipped = false;
		phase = 'reveal';
	}

	function advance() {
		if (phase !== 'reveal' || !current) return;
		if (!flipped) {
			flipped = true;
			sfx.flip();
			const level = currentLevel;
			setTimeout(() => sfx.reveal(level), 320);
			return;
		}
		if (index < cards.length - 1) {
			index += 1;
			flipped = false;
		} else {
			phase = 'summary';
		}
	}

	function revealAll() {
		if (phase === 'reveal') phase = 'summary';
	}

	function restart() {
		phase = 'ready';
		cards = [];
	}

	function toggleSound() {
		muted = !muted;
		setMuted(muted);
	}

	function onKey(/** @type {KeyboardEvent} */ e) {
		if (phase !== 'reveal') return;
		if (e.key === ' ' || e.key === 'Enter' || e.key === 'ArrowRight') {
			e.preventDefault();
			advance();
		} else if (e.key === 'Escape') {
			revealAll();
		}
	}

	// Glisser vers la gauche pour passer à la carte suivante (comme sur mobile).
	let swipeStart = /** @type {number | null} */ (null);
	let swiped = false;
	function swipeDown(/** @type {PointerEvent} */ e) {
		swipeStart = e.clientX;
		swiped = false;
	}
	function swipeUp(/** @type {PointerEvent} */ e) {
		if (swipeStart === null) return;
		const dx = e.clientX - swipeStart;
		swipeStart = null;
		if (flipped && dx < -60) {
			swiped = true;
			advance();
		}
	}
	function cardClick() {
		if (swiped) {
			swiped = false;
			return;
		}
		advance();
	}

	/** Sortie d'une carte : elle part vers la gauche en tournant. */
	function swipeOut(/** @type {Element} */ _node, { duration = 380 } = {}) {
		return {
			duration,
			easing: cubicOut,
			css: (/** @type {number} */ t) =>
				`transform: translateX(${(1 - t) * -320}px) rotate(${(1 - t) * -16}deg); opacity: ${t};`
		};
	}

	/** Arrivée d'une carte depuis le paquet, sous la précédente. */
	function dealIn(/** @type {Element} */ _node, { duration = 450, first = false } = {}) {
		return {
			duration,
			easing: cubicOut,
			css: (/** @type {number} */ t) =>
				first
					? `transform: translateY(${(1 - t) * 140}px) scale(${0.8 + t * 0.2}); opacity: ${t};`
					: `transform: translateY(${(1 - t) * 24}px) scale(${0.94 + t * 0.06}); opacity: ${0.4 + t * 0.6};`
		};
	}
</script>

<svelte:head>
	<title>Booster | Holberton's Card Game</title>
</svelte:head>

<svelte:window onkeydown={onKey} />

<div class="scene" style:--amb={ambient} class:push={phase === 'charging' || phase === 'torn'}>
	<div class="sky" aria-hidden="true"></div>
	<div class="watermark" aria-hidden="true"><span class="seahorse"></span></div>
	<div class="horizon" aria-hidden="true"></div>

	<header class="bar">
		<a class="back" href="/">‹ Accueil</a>
		<div class="bar-title">
			<span class="bar-mark"><span class="seahorse"></span></span>
			<span>Saison 1</span>
		</div>
		<div class="bar-right">
			<span class="chip mono" class:ready={!locked}>
				{locked ? formatCountdown(remaining) : '1 booster prêt'}
			</span>
			<button class="chip mono" onclick={toggleSound} aria-pressed={!muted}>
				{muted ? 'son off' : 'son on'}
			</button>
		</div>
	</header>

	{#if flash}
		<div class="flash" out:fade={{ duration: 260 }}></div>
	{/if}

	<main class="stage">
		{#if phase === 'ready' || phase === 'charging' || phase === 'torn'}
			<section class="opening">
				<BoosterPack
					{phase}
					disabled={locked && phase === 'ready'}
					count={game.boosterSize}
					ontear={tear}
				/>

				<div class="controls" class:hidden={phase !== 'ready'}>
					<p class="hint mono">
						{locked
							? 'Reviens quand le compte à rebours est terminé'
							: 'Glisse le doigt le long du haut pour déchirer'}
					</p>
					<button class="open-btn" disabled={locked} onclick={tear}>
						<span class="open-main">Ouvrir</span>
						<span class="open-side mono">
							{locked
								? `dans ${formatCountdown(remaining)}`
								: `Gratuit · ${game.boosterSize} cartes`}
						</span>
					</button>
					{#if topOdds}
						<p class="odds mono">{topOdds.name} : {topOdds.pct} % de chance par carte</p>
					{/if}
					{#if error}<p class="error" role="alert">{error}</p>{/if}
				</div>
			</section>
		{:else if phase === 'reveal' && current}
			<section class="reveal">
				<div class="slot-card" role="presentation" onpointerdown={swipeDown} onpointerup={swipeUp}>
					{#key index}
						<div
							class="current"
							in:dealIn={{ first: index === 0, duration: index === 0 ? 550 : 420 }}
							out:swipeOut
						>
							<Card
								card={current}
								size="lg"
								faceDown={!flipped}
								glow={!flipped && currentLevel > 0}
								aura={flipped}
								onclick={cardClick}
							/>
							{#if flipped && current.is_new}
								<span class="new" in:scale={{ duration: 280, start: 1.7 }}>Nouvelle</span>
							{/if}
						</div>
					{/key}
				</div>

				<div class="caption">
					{#if flipped}
						<div in:fly={{ y: 10, duration: 300, delay: 250 }}>
							<p class="cap-rarity mono" style:color={rarityOf(current.rarity_id)?.color}>
								{rarityOf(current.rarity_id)?.name}
							</p>
							<h1 class="cap-name">{current.name}</h1>
							{#if current.subtitle}<p class="cap-sub">{current.subtitle}</p>{/if}
						</div>
					{/if}
				</div>

				<div class="strip" aria-label="Progression du booster">
					{#each cards as c, i (c.user_card_id)}
						{@const done = i < index || (i === index && flipped)}
						<span
							class="mini"
							class:done
							class:cur={i === index}
							style:--rc={rarityOf(c.rarity_id)?.color}
						>
							{#if done}
								{#if c.image_url}
									<img src={c.image_url} alt="" />
								{:else}
									<b>{initials(c.name)}</b>
								{/if}
							{/if}
						</span>
					{/each}
				</div>

				<div class="reveal-actions">
					<span class="mono">
						{flipped ? 'Glisse ou touche pour la suivante' : 'Touche la carte pour la retourner'}
					</span>
					<button class="chip-btn" onclick={revealAll}>Tout révéler</button>
				</div>
				<p class="keys mono">Espace : suivante · Échap : tout révéler</p>
			</section>
		{:else if phase === 'summary'}
			<section class="summary">
				<p class="best-label mono">Meilleure carte</p>
				<div class="fan" style:--n={fan.length}>
					{#each fan as f, i (f.card.user_card_id)}
						<div
							class="fan-card"
							class:best={f.d === 0}
							style:--d={f.d}
							style:--ad={Math.abs(f.d)}
							in:fly={{ y: 120, delay: 80 + i * 90, duration: 480, easing: cubicOut }}
						>
							<Card card={f.card} size="sm" aura={f.d === 0} />
							{#if f.card.is_new}<span class="new small">Nouvelle</span>{/if}
						</div>
					{/each}
				</div>

				<div class="summary-actions">
					<button class="open-btn" disabled={locked} onclick={restart}>
						<span class="open-main">Ouvrir un autre</span>
						<span class="open-side mono"
							>{locked ? `dans ${formatCountdown(remaining)}` : 'prêt'}</span
						>
					</button>
					<a class="chip-btn" href="/collection">Voir la collection</a>
					<a class="chip-btn" href="/">Accueil</a>
				</div>
			</section>
		{/if}
	</main>
</div>

<style>
	@property --amb {
		syntax: '<color>';
		inherits: true;
		initial-value: #e1003c;
	}

	/* ---------- Scène ---------- */
	.scene {
		position: fixed;
		inset: 0;
		z-index: 20;
		overflow: hidden auto;
		display: grid;
		grid-template-rows: auto 1fr;
		background:
			radial-gradient(
				ellipse 65% 50% at 50% 42%,
				color-mix(in srgb, var(--amb) 20%, transparent),
				transparent 70%
			),
			radial-gradient(
				ellipse 120% 55% at 50% 105%,
				color-mix(in srgb, var(--amb) 16%, transparent),
				transparent 65%
			),
			#0a090e;
		transition: --amb 0.9s ease;
	}
	.sky {
		position: absolute;
		inset: 0;
		pointer-events: none;
		background-image:
			radial-gradient(circle, rgb(255 255 255 / 55%) 0 1px, transparent 1.5px),
			radial-gradient(circle, rgb(255 236 200 / 35%) 0 1px, transparent 1.5px),
			radial-gradient(circle, rgb(255 255 255 / 25%) 0 0.7px, transparent 1.2px);
		background-size:
			173px 151px,
			97px 113px,
			61px 67px;
		background-position:
			13px 41px,
			57px 7px,
			29px 23px;
		animation: twinkle 6s ease-in-out infinite alternate;
	}
	.watermark {
		position: absolute;
		right: -6vw;
		top: 8vh;
		height: 84vh;
		color: rgb(255 255 255 / 3%);
		transform: rotate(8deg);
		pointer-events: none;
	}
	.watermark .seahorse {
		height: 100%;
	}
	.horizon {
		position: absolute;
		left: 0;
		right: 0;
		bottom: 0;
		height: 28vh;
		pointer-events: none;
		background: linear-gradient(180deg, transparent, rgb(0 0 0 / 45%));
		border-top: 1px solid rgb(255 255 255 / 3%);
	}

	.bar {
		position: relative;
		z-index: 5;
		display: flex;
		align-items: center;
		gap: 12px;
		padding: 14px 20px;
	}
	.back {
		color: var(--fg2);
		text-decoration: none;
		font-weight: 700;
		font-size: 0.9rem;
	}
	.back:hover {
		color: var(--fg);
	}
	.bar-title {
		position: absolute;
		left: 50%;
		transform: translateX(-50%);
		display: flex;
		align-items: center;
		gap: 8px;
		font-family: var(--disp);
		font-weight: 800;
	}
	.bar-mark {
		display: grid;
		place-items: center;
		width: 22px;
		height: 22px;
		border-radius: 7px;
		background: var(--acc);
		color: #fff;
		transform: rotate(-4deg);
	}
	.bar-mark .seahorse {
		height: 16px;
	}
	.bar-right {
		margin-left: auto;
		display: flex;
		gap: 8px;
	}
	.chip {
		padding: 5px 10px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: rgb(21 20 26 / 80%);
		color: var(--mut);
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.04em;
	}
	.chip.ready {
		color: var(--gold);
		border-color: rgb(245 197 24 / 35%);
	}
	button.chip {
		cursor: pointer;
	}
	button.chip:hover {
		color: var(--fg);
	}

	.stage {
		position: relative;
		z-index: 2;
		display: grid;
		place-items: center;
		padding: 2vh 16px 6vh;
		transition: transform 1s cubic-bezier(0.2, 0.8, 0.2, 1);
	}
	.push .stage {
		transform: scale(1.04);
	}

	.flash {
		position: fixed;
		inset: 0;
		z-index: 30;
		pointer-events: none;
		background: radial-gradient(
			circle at 50% 38%,
			rgb(255 250 235 / 95%) 0%,
			rgb(255 236 200 / 45%) 12%,
			transparent 34%
		);
	}

	/* ---------- Avant l'ouverture ---------- */
	.opening {
		display: grid;
		justify-items: center;
		gap: 34px;
		padding-top: 2vh;
	}
	.controls {
		display: grid;
		justify-items: center;
		gap: 14px;
		transition:
			opacity 0.35s,
			transform 0.35s;
	}
	.controls.hidden {
		opacity: 0;
		transform: translateY(16px);
		pointer-events: none;
	}
	.hint {
		margin: 0;
		font-size: 0.75rem;
		color: var(--fg2);
	}
	.odds {
		margin: 0;
		font-size: 0.7rem;
		color: var(--mut);
	}
	.error {
		margin: 0;
		color: #ff8fa3;
	}
	.open-btn {
		display: flex;
		align-items: center;
		gap: 14px;
		padding: 13px 26px;
		border: 0;
		border-radius: var(--r-pill);
		background: linear-gradient(180deg, var(--acc2), var(--acc) 60%);
		color: #fff;
		font: inherit;
		cursor: pointer;
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 25%),
			0 10px 30px rgb(225 0 60 / 35%);
		transition:
			transform 0.15s,
			filter 0.15s;
	}
	.open-btn:hover:not(:disabled) {
		transform: translateY(-1px);
		filter: brightness(1.08);
	}
	.open-btn:disabled {
		cursor: not-allowed;
		background: var(--raise);
		color: var(--fg2);
		box-shadow: inset 0 0 0 1px var(--line2);
	}
	.open-main {
		font-family: var(--disp);
		font-weight: 800;
		font-size: 1.1rem;
	}
	.open-side {
		padding-left: 14px;
		border-left: 1px solid rgb(255 255 255 / 30%);
		font-size: 0.72rem;
		opacity: 0.85;
	}

	/* ---------- Révélation ---------- */
	.reveal {
		display: grid;
		justify-items: center;
		gap: 14px;
	}
	.slot-card {
		display: grid;
		touch-action: pan-y;
	}
	.current {
		grid-area: 1 / 1;
		position: relative;
	}
	.new {
		position: absolute;
		top: -12px;
		left: 50%;
		transform: translateX(-50%) rotate(-3deg);
		padding: 5px 14px;
		border-radius: var(--r-pill);
		background: #fff;
		color: #15141a;
		font-family: var(--pixel);
		font-size: 0.55rem;
		text-transform: uppercase;
		box-shadow: 0 6px 18px rgb(0 0 0 / 45%);
		z-index: 2;
	}
	.new.small {
		top: -10px;
		font-size: 0.45rem;
		padding: 4px 10px;
	}
	.caption {
		min-height: 86px;
		text-align: center;
	}
	.cap-rarity {
		margin: 0;
		font-size: 0.72rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.14em;
	}
	.cap-name {
		margin: 2px 0;
		font-size: clamp(1.5rem, 4vw, 2rem);
	}
	.cap-sub {
		margin: 0;
		color: var(--fg2);
		font-size: 0.9rem;
	}
	.strip {
		display: flex;
		gap: 6px;
	}
	.mini {
		width: 24px;
		height: 33px;
		display: grid;
		place-items: center;
		overflow: hidden;
		border-radius: 4px;
		background: rgb(255 255 255 / 4%);
		box-shadow: inset 0 0 0 1px var(--line2);
		transition: box-shadow 0.3s;
	}
	.mini.cur {
		box-shadow:
			inset 0 0 0 1px var(--fg2),
			0 0 0 2px rgb(255 255 255 / 10%);
	}
	.mini.done {
		background: color-mix(in srgb, var(--rc) 35%, #15141a);
		box-shadow: inset 0 0 0 1.5px var(--rc);
	}
	.mini img {
		width: 100%;
		height: 100%;
		object-fit: cover;
	}
	.mini b {
		font-size: 0.55rem;
		color: #fff;
	}
	.reveal-actions {
		display: flex;
		align-items: center;
		gap: 14px;
		color: var(--fg2);
		font-size: 0.75rem;
	}
	.keys {
		margin: 0;
		font-size: 0.65rem;
		color: var(--dim);
	}
	.chip-btn {
		padding: 8px 14px;
		border-radius: var(--r-md);
		border: 1px solid var(--line2);
		background: rgb(21 20 26 / 85%);
		color: var(--fg);
		font: inherit;
		font-size: 0.85rem;
		font-weight: 700;
		text-decoration: none;
		cursor: pointer;
	}
	.chip-btn:hover {
		border-color: var(--dim);
	}

	/* ---------- Récapitulatif en éventail ---------- */
	.summary {
		display: grid;
		justify-items: center;
		gap: 10px;
		padding-top: 2vh;
	}
	.best-label {
		margin: 0;
		font-size: 0.72rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.14em;
		color: color-mix(in srgb, var(--amb) 70%, #fff);
	}
	.fan {
		display: flex;
		justify-content: center;
		align-items: flex-start;
		padding: 44px 0 40px;
	}
	.fan-card {
		position: relative;
		margin: 0 -18px;
		z-index: calc(10 - var(--ad));
		transform: translateY(calc(var(--ad) * var(--ad) * 9px)) rotate(calc(var(--d) * 7deg));
		transform-origin: 50% 120%;
		transition: transform 0.25s;
	}
	.fan-card.best {
		transform: translateY(-14px) scale(1.12);
		z-index: 20;
	}
	.fan-card:hover {
		z-index: 30;
	}
	.summary-actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: center;
		gap: 10px;
	}

	@keyframes twinkle {
		to {
			opacity: 0.55;
		}
	}

	@media (max-width: 640px) {
		.bar-title {
			display: none;
		}
		.fan-card {
			margin: 0 -48px;
		}
		.fan {
			transform: scale(0.72);
			transform-origin: 50% 0;
			margin-bottom: -60px;
		}
	}
	@media (prefers-reduced-motion: reduce) {
		.sky {
			animation: none;
		}
		.stage {
			transition: none;
		}
	}
</style>

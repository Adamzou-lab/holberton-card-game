<script>
	import { beforeNavigate } from '$app/navigation';
	import { page } from '$app/state';
	import { onDestroy } from 'svelte';
	import { fade, fly, scale } from 'svelte/transition';
	import { cubicOut } from 'svelte/easing';
	import BoosterPack from '#lib/components/BoosterPack.svelte';
	import Card from '#lib/components/Card.svelte';
	import { useServerClock } from '#lib/clock.svelte.js';
	import { buyOptions, formatCoins } from '#lib/coins.js';
	import { formatCountdown, initials, sortForReveal } from '#lib/format.js';
	import { prefersReducedMotion } from 'svelte/motion';
	import { boosterOdds } from '#lib/boosters.js';
	import { markNewCharacters } from '#lib/characters.js';
	import {
		buyBoosters,
		openGiftBooster,
		rateMultiplier,
		game,
		refreshBoosterStatus,
		refreshProfile,
		serverNow,
		openBooster,
		rarityLevel,
		rarityOf,
		withImageUrls
	} from '#lib/game.svelte.js';
	import { Particles } from '#lib/particles.js';
	import { REVEAL_AT, fxFor, tierOf } from '#lib/rarity-fx.js';
	import { isMuted, setMuted, sfx } from '#lib/sfx.js';

	/** @typedef {'ready' | 'charging' | 'torn' | 'reveal' | 'summary'} Phase */

	const clock = useServerClock();

	// Booster choisi : celui de l'adresse (?b=randonnee), sinon le dernier ouvert sur cet appareil.
	const STORE = 'hcg-booster';
	function storedBooster() {
		try {
			return localStorage.getItem(STORE);
		} catch {
			return null;
		}
	}
	let selectedId = $state(page.url.searchParams.get('b') ?? storedBooster() ?? 'holberton');
	const choices = $derived(game.boosters.filter((b) => b.is_active));
	/** Tous les boosters fermés (et pas seulement pas encore chargés). */
	const closedAll = $derived(game.catalogLoaded && !choices.length);
	const selected = $derived(
		choices.find((b) => b.id === selectedId) ?? choices.find((b) => b.available) ?? choices[0]
	);
	const packColor = $derived(selected?.color ?? '#e1003c');

	/** @param {string} id */
	function choose(id) {
		if (phase !== 'ready') return;
		selectedId = id;
		error = '';
		try {
			localStorage.setItem(STORE, id);
		} catch {
			// Stockage indisponible : le choix ne sera simplement pas retenu.
		}
	}

	/** @type {Phase} */
	let phase = $state('ready');
	/** @type {any[]} */
	let cards = $state([]);
	let index = $state(0);
	let flipped = $state(false);
	let flash = $state(false);
	let error = $state('');
	let muted = $state(isMuted());

	const RAINBOW = ['#ff4d6d', '#f5c518', '#3fbf7f', '#4dd6ff', '#b072ff', '#ff8fd0'];

	const remaining = $derived(game.nextBoosterAt - clock.now);
	const locked = $derived(remaining > 0);
	// Achat avec des Hippo Coins : x1, la moitié du maximum et le maximum (5 au plus).
	const coins = $derived(game.profile?.hippo_coins ?? 0);
	const buyChoices = $derived(buyOptions(coins, game.boosterPrice));
	/** Nombre de boosters ouverts dans la série en cours. */
	let packs = $state(1);

	// Comme sur Kyara : on choisit le nombre de boosters (×N), puis un seul bouton « Ouvrir ».
	// Le booster gratuit passe en premier ; au-delà, on paie en Hippo Coins.
	const amounts = $derived([...new Set([1, ...buyChoices])]);
	let wanted = $state(1);
	const amount = $derived(Math.max(...amounts.filter((n) => n <= wanted), 1));
	const free = $derived(!locked && amount === 1);
	// Boosters offerts (cadeaux des annonces) : utilisés après le gratuit, avant les Hippo Coins.
	const gifts = $derived(game.profile?.gift_boosters ?? 0);
	const useGift = $derived(!free && amount === 1 && gifts > 0);
	const cost = $derived(free || useGift ? 0 : amount * game.boosterPrice);
	const canOpen = $derived(!!selected?.available && (free || useGift || coins >= cost));

	// Confirmation avant un booster payant (désactivable, retenu sur cet appareil).
	const WARN = 'hcg-paid-warning';
	let confirmPaid = $state(/** @type {{ n: number } | null} */ (null));
	let noWarn = $state(false);
	/** Change quand on annule : le paquet à moitié déchiré revient à son état initial. */
	let packKey = $state(0);

	function cancelPaid() {
		confirmPaid = null;
		packKey += 1;
	}
	function warnEnabled() {
		try {
			return localStorage.getItem(WARN) !== 'off';
		} catch {
			return true;
		}
	}
	const current = $derived(cards[index]);
	const currentLevel = $derived(current ? rarityLevel(current.rarity_id) : 0);

	/** Niveau d'effet (0 à 5) d'une rareté. @param {string} rarityId */
	const tierFor = (rarityId) => tierOf(rarityLevel(rarityId), game.rarities.length);
	const currentFx = $derived(fxFor(current ? tierFor(current.rarity_id) : 0));

	// Mise en scène de la révélation.
	let busy = $state(false);
	let suspense = $state(false);
	let shake = $state(0);
	let flipMs = $state(750);
	/** @type {{ color: string, rainbow: boolean } | null} */
	let rays = $state(null);
	/** @type {{ key: number, color: string } | null} */
	let flashFx = $state(null);
	/** @type {{ key: number, text: string, color: string, tier: number } | null} */
	let banner = $state(null);
	/** @type {{ key: number, letter: string, color: string } | null} */
	let stamp = $state(null);
	/** @type {HTMLElement | undefined} */
	let currentEl = $state();

	// Halo derrière la pile : couleur de la meilleure carte encore cachée.
	const halo = $derived.by(() => {
		const hidden = cards.filter((_, i) => i > index || (i === index && !flipped));
		let best = null;
		for (const c of hidden)
			if (!best || rarityLevel(c.rarity_id) > rarityLevel(best.rarity_id)) best = c;
		if (!best) return null;
		const tier = tierFor(best.rarity_id);
		return { color: rarityOf(best.rarity_id)?.color ?? '#ffffff', tier, rainbow: tier >= 5 };
	});

	// Particules : une couche par-dessus la scène, avec des poussières d'ambiance.
	/** @type {HTMLCanvasElement | undefined} */
	let canvas = $state();
	/** @type {Particles | null} */
	let particles = null;
	$effect(() => {
		if (!canvas) return;
		const p = new Particles(canvas);
		particles = p;
		return () => {
			p.destroy();
			particles = null;
		};
	});

	// Chance de chaque rareté sur une carte, pour le booster choisi (rien pour un booster secret).
	const odds = $derived(
		boosterOdds(game.rarities, selected?.rarity_ids, (id) => rateMultiplier(id, clock.now))
	);
	/** Événements de taux en cours, annoncés au-dessus des chances. */
	const liveEvents = $derived(
		game.rateEvents.filter(
			(e) =>
				new Date(e.starts_at).getTime() <= clock.now && new Date(e.ends_at).getTime() > clock.now
		)
	);

	// Couleur d'ambiance de la scène : celle de la rareté dès qu'elle dépasse commune.
	const ambient = $derived.by(() => {
		if (phase === 'reveal' && current && currentLevel > 0) {
			return rarityOf(current.rarity_id)?.color ?? packColor;
		}
		if (phase === 'summary' && fan.length) {
			const best = fan.find((f) => f.d === 0)?.card;
			if (best && rarityLevel(best.rarity_id) > 0)
				return rarityOf(best.rarity_id)?.color ?? packColor;
		}
		return packColor;
	});

	$effect(() => {
		if (!prefersReducedMotion.current) particles?.ambient(ambient, 26);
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

	/** Récapitulatif d'une série : de la meilleure carte à la moins rare. */
	const haul = $derived(
		cards
			.map((card, i) => ({ card, i }))
			.sort((a, b) => rarityLevel(b.card.rarity_id) - rarityLevel(a.card.rarity_id) || a.i - b.i)
			.map((r) => r.card)
	);

	const wait = (/** @type {number} */ ms) => new Promise((resolve) => setTimeout(resolve, ms));

	function open() {
		if (phase !== 'ready' || !canOpen) return;
		if (free) return tear();
		if (useGift) return gift();
		if (warnEnabled()) {
			noWarn = false;
			confirmPaid = { n: amount };
			return;
		}
		buy(amount);
	}

	function confirmBuy() {
		const n = confirmPaid?.n ?? 1;
		if (noWarn) {
			try {
				localStorage.setItem(WARN, 'off');
			} catch {
				// Stockage indisponible : la confirmation reviendra la prochaine fois.
			}
		}
		confirmPaid = null;
		buy(n);
	}

	/** Relance la même série que celle qu'on vient d'ouvrir. */
	function again() {
		const n = packs;
		restart();
		wanted = n;
		open();
	}

	/** Booster gratuit : soumis au délai. */
	function tear() {
		const id = selected?.id;
		if (locked || !id) return;
		run(() => openBooster(id), 1, 'free');
	}

	/** Booster offert : ni délai ni Hippo Coins. */
	function gift() {
		const id = selected?.id;
		if (!id) return;
		run(() => openGiftBooster(id), 1, 'gift');
	}

	/**
	 * Boosters achetés en Hippo Coins, ouverts à la suite.
	 * @param {number} count
	 */
	function buy(count) {
		const id = selected?.id;
		if (!id) return;
		run(() => buyBoosters(id, count), count, 'paid');
	}

	/** La page a été quittée : les attentes en cours ne jouent plus ni son ni effet. */
	let alive = true;
	onDestroy(() => {
		alive = false;
		game.opening = false;
		game.keepPage = false;
	});

	// Pendant l'ouverture et la révélation, les annonces attendent pour ne pas couper l'effet.
	$effect(() => {
		game.opening = phase === 'charging' || phase === 'torn' || phase === 'reveal';
		// Le résumé du tirage reste affiché : une nouvelle version du site attend qu'on le quitte.
		game.keepPage = game.opening || phase === 'summary';
	});

	// Pendant la montée et la déchirure, le tirage est déjà fait : on ne quitte pas la page.
	beforeNavigate(({ cancel }) => {
		if (phase === 'charging' || phase === 'torn') cancel();
	});

	/**
	 * Rejette au bout de ms millisecondes (serveur qui ne répond plus).
	 * @template T
	 * @param {Promise<T>} promise
	 * @param {number} ms
	 * @returns {Promise<T>}
	 */
	function withTimeout(promise, ms) {
		return Promise.race([
			promise,
			new Promise((_, reject) => setTimeout(() => reject({ timeout: true }), ms))
		]);
	}

	/**
	 * Ouverture commune : tirage côté serveur, puis déchirure et révélation de toutes les cartes.
	 * @param {() => Promise<any[]>} draw
	 * @param {number} count nombre de boosters ouverts
	 * @param {'free' | 'gift' | 'paid'} mode booster gratuit, offert ou acheté en Hippo Coins
	 */
	async function run(draw, count, mode) {
		if (phase !== 'ready' || !selected?.available) return;
		error = '';
		phase = 'charging';
		sfx.charge();
		const coinsBefore = coins;
		const giftsBefore = gifts;
		const freeBefore = game.nextBoosterAt <= serverNow();
		try {
			// La montée en tension dure au moins 1,1 s, même si le serveur répond plus vite.
			const [drawn] = await Promise.all([withTimeout(draw(), 20_000), wait(1100)]);
			if (!alive) return;
			cards = await withImageUrls(markNewCharacters(sortForReveal(drawn, game.rarities)));
			packs = count;
		} catch (e) {
			if (!alive) return;
			phase = 'ready';
			const hint = /** @type {any} */ (e)?.hint;
			// Réponse perdue ou trop lente (pas un refus explicite du serveur) : le tirage a peut-être
			// eu lieu, on le vérifie.
			await Promise.all([refreshProfile(), refreshBoosterStatus()]);
			const consumed =
				!hint &&
				(mode === 'paid'
					? (game.profile?.hippo_coins ?? coinsBefore) < coinsBefore
					: mode === 'gift'
						? (game.profile?.gift_boosters ?? giftsBefore) < giftsBefore
						: freeBefore && game.nextBoosterAt > serverNow());
			// Le paquet à moitié déchiré revient à son état initial.
			packKey += 1;
			error = consumed
				? "Ton booster a bien été ouvert, mais l'affichage n'a pas pu suivre : tes cartes sont dans ta collection."
				: /** @type {any} */ (e)?.timeout
					? 'Le serveur met du temps à répondre. Réessaie dans un instant.'
					: hint === 'cooldown'
						? "Ton prochain booster n'est pas encore prêt."
						: hint === 'not_enough_coins'
							? "Tu n'as pas assez d'Hippo Coins."
							: hint === 'empty_catalog'
								? "Aucune carte n'est encore disponible."
								: hint === 'unknown_booster'
									? "Ce booster n'est pas ouvert pour le moment."
									: hint === 'bad_count'
										? 'Entre 1 et 5 boosters à la fois.'
										: "Le booster n'a pas pu être ouvert. Réessaie dans un instant.";
			return;
		}
		sfx.tear();
		// Éclats de l'emballage le long de la ligne de déchirure.
		const pack = document.querySelector('.scene .wrap')?.getBoundingClientRect();
		if (particles && pack && !prefersReducedMotion.current) {
			particles.burst(pack.left + pack.width / 2, pack.top + pack.height * 0.17, {
				count: 46,
				colors: [packColor, '#ffffff', '#f5c518', '#ffffff'],
				shape: 'shard',
				speed: [140, 520],
				size: [3, 9],
				life: [0.8, 1.6],
				gravity: 420
			});
		}
		phase = 'torn';
		flash = true;
		await wait(260);
		flash = false;
		await wait(700);
		index = 0;
		flipped = false;
		phase = 'reveal';
	}

	async function advance() {
		if (phase !== 'reveal' || !current || busy) return;
		if (!flipped) {
			busy = true;
			const card = current;
			const tier = tierFor(card.rarity_id);
			const fx = fxFor(tier);
			const reduced = prefersReducedMotion.current;
			// Suspense avant les cartes très rares : écran assombri, carte qui vibre, son qui monte.
			if (fx.suspense && !reduced) {
				suspense = true;
				sfx.riser(tier >= 5 ? 1.2 : 0.8);
				sfx.rumble(tier >= 5 ? 1.2 : 0.8);
				await wait(fx.suspenseMs);
				suspense = false;
				if (!alive) return;
			}
			flipMs = reduced ? 260 : fx.flipMs;
			flipped = true;
			sfx.flip();
			await wait(flipMs * REVEAL_AT);
			if (!alive) return;
			revealEffects(card, tier);
			// Une touche pendant la fin du retournement ne fait pas sauter la carte.
			await wait(flipMs * (1 - REVEAL_AT));
			busy = false;
			return;
		}
		sfx.whoosh();
		rays = null;
		stamp = null;
		if (index < cards.length - 1) {
			index += 1;
			flipped = false;
		} else {
			phase = 'summary';
		}
	}

	/**
	 * Effets au moment où la carte se dévoile, de plus en plus forts avec la rareté.
	 * @param {any} card
	 * @param {number} tier
	 */
	function revealEffects(card, tier) {
		const fx = fxFor(tier);
		const color = rarityOf(card.rarity_id)?.color ?? '#ffffff';
		sfx.reveal(tier);
		const rect = currentEl?.getBoundingClientRect();
		if (particles && rect && fx.burst) {
			const x = rect.left + rect.width / 2;
			const y = rect.top + rect.height / 2;
			const colors = fx.rainbow
				? RAINBOW
				: tier >= 4
					? [color, '#fff6d0', '#ffffff']
					: [color, '#ffffff'];
			particles.burst(x, y, {
				count: fx.burst,
				colors,
				speed: [120, 260 + tier * 110],
				size: [1.5, 3 + tier * 0.6],
				life: [0.6, 1.2 + tier * 0.2]
			});
			if (fx.stars) {
				particles.burst(x, y, {
					count: Math.round(fx.burst / 3),
					colors,
					shape: 'star',
					speed: [60, 300],
					size: [3, 6],
					life: [0.9, 1.8],
					drag: 2.4
				});
			}
			if (fx.streaks) {
				particles.burst(x, y, {
					count: 40,
					colors,
					shape: 'streak',
					speed: [700, 1300],
					size: [2, 4],
					life: [0.4, 0.8],
					drag: 3
				});
			}
		}
		if (tier >= 4) {
			const key = Date.now();
			const name = rarityOf(card.rarity_id)?.name ?? '';
			rays = { color, rainbow: fx.rainbow };
			flashFx = { key, color: fx.rainbow ? '#ffffff' : color };
			banner = { key, text: name, color, tier };
			stamp = { key, letter: name.charAt(0).toUpperCase(), color };
			if (!prefersReducedMotion.current) {
				shake = fx.shake;
				setTimeout(() => (shake = 0), 700);
			}
		}
	}

	// « Passer à la prochaine Épique ou + » dans les grosses séries, comme sur Kyara.
	const skipLevel = $derived(
		Math.max(
			Math.min(2, game.rarities.length - 1),
			current ? rarityLevel(current.rarity_id) + 1 : 0
		)
	);
	const skipTo = $derived.by(() => {
		for (let i = index + 1; i < cards.length; i++) {
			if (rarityLevel(cards[i].rarity_id) >= skipLevel) return i;
		}
		return -1;
	});
	const skipLabel = $derived(
		skipLevel >= game.rarities.length - 1
			? `Passer à la prochaine ${game.rarities.at(-1)?.name ?? ''}`
			: `Passer à la prochaine ${game.rarities[skipLevel]?.name ?? ''} ou +`
	);

	function skip() {
		if (phase !== 'reveal' || busy || skipTo < 0) return;
		rays = null;
		stamp = null;
		banner = null;
		flipped = false;
		index = skipTo;
		sfx.whoosh();
	}

	function revealAll() {
		if (phase !== 'reveal' || busy) return;
		rays = null;
		stamp = null;
		phase = 'summary';
	}

	function restart() {
		phase = 'ready';
		wanted = 1;
		cards = [];
		rays = null;
		banner = null;
		stamp = null;
		particles?.clear();
	}

	function toggleSound() {
		muted = !muted;
		setMuted(muted);
	}

	function onKey(/** @type {KeyboardEvent} */ e) {
		if (confirmPaid && e.key === 'Escape') {
			cancelPaid();
			return;
		}
		if (phase !== 'reveal' || e.repeat) return;
		// Un bouton qui a le focus (Tout révéler, Passer, son) garde son action.
		const target = /** @type {HTMLElement | null} */ (e.target);
		if ((e.key === ' ' || e.key === 'Enter') && target?.closest?.('button, a, input')) return;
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

<div
	class="scene"
	style:--amb={ambient}
	style:--oc={packColor}
	class:push={phase === 'charging' || phase === 'torn'}
>
	<div class="sky" aria-hidden="true"></div>
	<div class="watermark" aria-hidden="true"><span class="seahorse"></span></div>
	<div class="horizon" aria-hidden="true"></div>

	<header class="bar">
		<a class="back" href="/">‹ Accueil</a>
		<div class="bar-title">
			<span class="bar-mark"><span class="seahorse"></span></span>
			<span>{selected?.name ?? 'Holberton'}</span>
		</div>
		<div class="bar-right">
			<span class="chip mono" class:ready={!locked}>
				{closedAll ? 'fermé' : locked ? formatCountdown(remaining) : '1 booster prêt'}
			</span>
			<span class="chip mono coins">{formatCoins(coins)}</span>
			<button class="chip mono" onclick={toggleSound} aria-pressed={!muted}>
				{muted ? 'son off' : 'son on'}
			</button>
		</div>
	</header>

	{#if flash}
		<div class="flash" out:fade={{ duration: 260 }}></div>
	{/if}

	<canvas class="fx-canvas" bind:this={canvas} aria-hidden="true"></canvas>
	<div class="vignette" class:dark={suspense} aria-hidden="true"></div>
	{#if flashFx}
		{#key flashFx.key}
			<div class="rflash" style:background={flashFx.color} aria-hidden="true"></div>
		{/key}
	{/if}

	<main class="stage" class:shake1={shake === 1} class:shake2={shake === 2}>
		{#if phase === 'ready' || phase === 'charging' || phase === 'torn'}
			<section class="opening">
				{#if choices.length > 1}
					<div
						class="booster-tabs"
						class:hidden={phase !== 'ready'}
						role="tablist"
						aria-label="Choisis ton booster"
					>
						{#each choices as b (b.id)}
							<button
								role="tab"
								aria-selected={b.id === selected?.id}
								class:on={b.id === selected?.id}
								class:soon={!b.available}
								style:--bc={b.color}
								disabled={phase !== 'ready'}
								onclick={() => choose(b.id)}
							>
								<i></i>{b.name}
								{#if !b.available}<small class="mono">bientôt</small>{/if}
							</button>
						{/each}
					</div>
				{/if}
				{#key packKey}
					<BoosterPack
						{phase}
						disabled={!canOpen && phase === 'ready'}
						count={game.boosterSize}
						color={packColor}
						name={selected?.name ?? 'Holberton'}
						ontear={open}
					/>
				{/key}

				<div class="controls" class:hidden={phase !== 'ready'}>
					{#if selected?.tagline}<p class="tagline">{selected.tagline}</p>{/if}
					<p class="hint mono">
						{!game.catalogLoaded
							? 'Chargement des boosters...'
							: closedAll
								? 'Les boosters sont fermés pour le moment : ils ouvrent très bientôt'
								: !selected?.available
									? 'Ce booster arrive bientôt : ses cartes ne sont pas encore en jeu'
									: free
										? 'Glisse le doigt le long du haut pour déchirer'
										: useGift
											? 'Booster offert : il ne touche pas à ton délai'
											: canOpen
												? locked
													? `Prochain gratuit dans ${formatCountdown(remaining)} : celui-ci se paie en Hippo Coins`
													: `Ces ${amount} boosters se paient en Hippo Coins : ton booster gratuit reste à ouvrir à part avec ×1`
												: `Prochain gratuit dans ${formatCountdown(remaining)}`}
					</p>
					{#if selected?.available && amounts.length > 1}
						<div class="qty" role="group" aria-label="Nombre de boosters à ouvrir">
							{#each amounts as n (n)}
								<button
									class:on={amount === n}
									aria-pressed={amount === n}
									onclick={() => (wanted = n)}>×{n}</button
								>
							{/each}
						</div>
					{/if}
					<button
						class="open-btn"
						class:paid={!free && !useGift}
						class:gift={useGift}
						disabled={!canOpen}
						onclick={open}
					>
						<span class="open-main">{amount > 1 ? `Ouvrir ×${amount}` : 'Ouvrir'}</span>
						<span class="open-side mono">
							{closedAll
								? 'fermé'
								: !selected?.available
									? 'bientôt'
									: free
										? `Gratuit · ${game.boosterSize} cartes`
										: useGift
											? `Offert · ${gifts} restant${gifts > 1 ? 's' : ''}`
											: coins >= cost
												? formatCoins(cost)
												: `dans ${formatCountdown(remaining)}`}
						</span>
					</button>
					{#if selected?.available && !free && !useGift && coins < cost}
						<p class="odds mono">
							Il te faut {formatCoins(cost)} pour en ouvrir un maintenant, tu as {formatCoins(
								coins
							)}.
							<a href="/collection">Recycle tes doublons</a>
						</p>
					{/if}
					{#if selected?.is_secret}
						<p class="odds mono">Contenu secret : ses cartes se découvrent en l'ouvrant</p>
					{:else if odds.length}
						{#each liveEvents as e (e.id)}
							<p class="event mono">
								{e.name} : {rarityOf(e.rarity_id)?.name ?? ''} ×{Number(e.multiplier)}
							</p>
						{/each}
						<ul class="odds-list mono" aria-label="Chance par carte">
							{#each odds as o (o.id)}
								<li style:--rc={o.color} class:boosted={o.boosted}>
									<i></i>{o.name} <b>{o.pct} %</b>
								</li>
							{/each}
						</ul>
					{/if}
					{#if game.pityLeft && selected?.available}
						<p class="odds mono">
							Plus haute rareté du booster garantie dans {game.pityLeft} booster{game.pityLeft > 1
								? 's'
								: ''} au plus
						</p>
					{/if}
					{#if error}<p class="error" role="alert">{error}</p>{/if}
				</div>
			</section>
		{:else if phase === 'reveal' && current}
			<section class="reveal">
				<div class="slot-card" role="presentation" onpointerdown={swipeDown} onpointerup={swipeUp}>
					{#if halo}
						<div
							class="halo"
							class:rainbow={halo.rainbow}
							style:--hc={halo.color}
							style:--hi={0.22 + halo.tier * 0.12}
							aria-hidden="true"
						></div>
					{/if}
					<div
						class="rays"
						class:on={!!rays}
						class:rainbow={rays?.rainbow}
						style:--rc={rays?.color ?? '#ffffff'}
						aria-hidden="true"
					></div>
					{#key index}
						<div
							class="current"
							bind:this={currentEl}
							in:dealIn={{ first: index === 0, duration: index === 0 ? 550 : 420 }}
							out:swipeOut
						>
							<div
								class="shake"
								class:tremble={!flipped && currentFx.tremble && !suspense}
								class:quake={suspense}
							>
								<Card
									card={current}
									size="lg"
									faceDown={!flipped}
									glow={!flipped && currentFx.tease}
									aura={flipped}
									{flipMs}
									onclick={cardClick}
								/>
							</div>
							{#if flipped && current.is_new_character}
								<span class="new char" in:scale={{ duration: 280, start: 1.7 }}
									>Nouveau personnage</span
								>
							{:else if flipped && current.is_new}
								<span class="new" in:scale={{ duration: 280, start: 1.7 }}>Nouvelle version</span>
							{/if}
							{#if stamp && flipped}
								{#key stamp.key}
									<span class="stamp" style:--sc={stamp.color} aria-hidden="true"
										>{stamp.letter}</span
									>
								{/key}
							{/if}
						</div>
					{/key}
					{#if banner}
						{#key banner.key}
							<div class="banner t{banner.tier}" style:--bc={banner.color} aria-hidden="true">
								<span>{banner.text}</span>
							</div>
						{/key}
					{/if}
				</div>

				<div class="caption">
					{#if flipped}
						<div in:fly={{ y: 10, duration: 300, delay: 250 }}>
							<p class="cap-rarity mono" style:color={rarityOf(current.rarity_id)?.color}>
								{rarityOf(current.rarity_id)?.name}
							</p>
							<h1 class="cap-name">{current.name}</h1>
							{#if current.title}<p class="cap-title">{current.title}</p>{/if}
							{#if current.subtitle}<p class="cap-sub">{current.subtitle}</p>{/if}
							{#if !current.is_new}
								<p class="cap-dup mono">
									Doublon · +{formatCoins(rarityOf(current.rarity_id)?.recycle_value ?? 0)} si recyclé
								</p>
							{/if}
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
					{#if cards.length >= 10 && skipTo > index}
						<button class="chip-btn" onclick={skip}>{skipLabel}</button>
					{/if}
					<button class="chip-btn" onclick={revealAll}>Tout révéler</button>
				</div>
				<p class="keys mono">Espace : suivante · Échap : tout révéler</p>
			</section>
		{:else if phase === 'summary'}
			<section class="summary">
				{#if packs > 1}
					<p class="best-label mono">{packs} boosters · {cards.length} cartes</p>
				{/if}
				<p class="best-label mono">Meilleure carte</p>
				{#if cards.length > 5}
					<div class="haul">
						{#each haul as card, i (card.user_card_id)}
							<div
								class="haul-card"
								class:best={i === 0}
								in:fly={{ y: 60, delay: 60 + i * 45, duration: 380, easing: cubicOut }}
							>
								<Card {card} size="sm" aura={i === 0} />
								{#if card.is_new_character}
									<span class="new small char">Nouveau personnage</span>
								{:else if card.is_new}
									<span class="new small">Nouvelle version</span>
								{/if}
							</div>
						{/each}
					</div>
				{:else}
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
								{#if f.card.is_new_character}
									<span class="new small char">Nouveau personnage</span>
								{:else if f.card.is_new}
									<span class="new small">Nouvelle version</span>
								{/if}
							</div>
						{/each}
					</div>
				{/if}

				<div class="summary-actions">
					{#if packs > 1 && coins >= packs * game.boosterPrice}
						<button class="open-btn paid" onclick={again}>
							<span class="open-main">Ouvrir encore ×{packs}</span>
							<span class="open-side mono">{formatCoins(packs * game.boosterPrice)}</span>
						</button>
					{/if}
					<button class="open-btn" disabled={locked && !buyChoices.length} onclick={restart}>
						<span class="open-main">Ouvrir un autre</span>
						<span class="open-side mono"
							>{!locked
								? 'prêt'
								: buyChoices.length
									? 'avec tes Hippo Coins'
									: `dans ${formatCountdown(remaining)}`}</span
						>
					</button>
					<a class="chip-btn" href="/collection">Voir la collection</a>
					<a class="chip-btn" href="/">Accueil</a>
				</div>
			</section>
		{/if}
	</main>

	{#if confirmPaid}
		<div
			class="paid-overlay"
			role="presentation"
			onclick={(e) => e.target === e.currentTarget && cancelPaid()}
		>
			<div class="paid-box" role="dialog" aria-modal="true" aria-label="Booster payant">
				<p class="mono paid-kicker">Booster payant</p>
				<h2>
					{confirmPaid.n > 1
						? `${confirmPaid.n} boosters ${selected?.name ?? ''}`
						: `Booster ${selected?.name ?? ''}`}
				</h2>
				<p class="muted-line">
					{locked
						? `Ton booster gratuit revient dans ${formatCountdown(remaining)}.`
						: 'Ton booster gratuit reste disponible : ouvre-le à part avec ×1.'}
				</p>
				<p class="mono balance">
					Ton solde : {formatCoins(coins)} → {formatCoins(
						coins - confirmPaid.n * game.boosterPrice
					)}
				</p>
				<label class="no-warn">
					<input type="checkbox" bind:checked={noWarn} />
					Ne plus me prévenir
				</label>
				<div class="paid-actions">
					<button class="chip-btn" onclick={cancelPaid}>Annuler</button>
					<button class="open-btn paid" onclick={confirmBuy}>
						<span class="open-main">Ouvrir</span>
						<span class="open-side mono">{formatCoins(confirmPaid.n * game.boosterPrice)}</span>
					</button>
				</div>
			</div>
		</div>
	{/if}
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
	.tagline {
		margin: 0;
		font-weight: 700;
		color: var(--fg);
	}
	.odds-list {
		display: flex;
		flex-wrap: wrap;
		justify-content: center;
		gap: 6px 12px;
		margin: 0;
		padding: 0;
		list-style: none;
		font-size: 0.7rem;
		color: var(--mut);
	}
	.odds-list li {
		display: flex;
		align-items: center;
		gap: 5px;
	}
	.odds-list i {
		width: 7px;
		height: 7px;
		border-radius: 50%;
		background: var(--rc);
	}
	.odds-list b {
		color: var(--fg2);
	}
	.booster-tabs {
		display: flex;
		flex-wrap: wrap;
		justify-content: center;
		gap: 8px;
		margin-bottom: -12px;
		transition: opacity 0.3s;
	}
	.booster-tabs.hidden {
		opacity: 0;
		pointer-events: none;
	}
	.booster-tabs button {
		display: flex;
		align-items: center;
		gap: 8px;
		padding: 8px 14px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: rgb(21 20 26 / 80%);
		color: var(--fg2);
		font: inherit;
		font-weight: 700;
		font-size: 0.85rem;
		cursor: pointer;
	}
	.booster-tabs button i {
		width: 10px;
		height: 10px;
		border-radius: 3px;
		background: var(--bc);
		box-shadow: 0 0 10px var(--bc);
	}
	.booster-tabs button.on {
		color: #fff;
		border-color: var(--bc);
		background: color-mix(in srgb, var(--bc) 24%, rgb(21 20 26 / 85%));
	}
	.booster-tabs button.soon {
		opacity: 0.6;
	}
	.booster-tabs small {
		font-size: 0.6rem;
		font-weight: 400;
		text-transform: uppercase;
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
		background: linear-gradient(180deg, color-mix(in srgb, var(--oc) 72%, #fff), var(--oc) 60%);
		color: #fff;
		font: inherit;
		cursor: pointer;
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 25%),
			0 10px 30px color-mix(in srgb, var(--oc) 35%, transparent);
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
	.new {
		white-space: nowrap;
	}
	.new.char {
		background: var(--acc);
		color: #fff;
		box-shadow:
			0 6px 18px rgb(0 0 0 / 45%),
			0 0 18px color-mix(in srgb, var(--acc) 60%, transparent);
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
	.cap-title {
		margin: 0 0 2px;
		font-weight: 700;
		color: #fff;
	}
	.cap-sub {
		margin: 0;
		color: var(--fg2);
		font-size: 0.9rem;
	}
	.strip {
		display: flex;
		flex-wrap: wrap;
		justify-content: center;
		gap: 6px;
		max-width: min(520px, 92vw);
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
	/* Récapitulatif d'une série : toutes les cartes, la meilleure en premier. */
	.haul {
		display: flex;
		flex-wrap: wrap;
		justify-content: center;
		gap: 22px 16px;
		max-width: 920px;
		padding: 24px 0 30px;
	}
	.haul-card {
		position: relative;
	}
	.haul-card.best {
		transform: scale(1.06);
	}
	.qty {
		display: flex;
		gap: 6px;
		padding: 4px;
		border-radius: var(--r-pill);
		background: rgb(21 20 26 / 80%);
		border: 1px solid var(--line2);
	}
	.qty button {
		min-width: 46px;
		padding: 6px 12px;
		border: 0;
		border-radius: var(--r-pill);
		background: none;
		color: var(--fg2);
		font-family: var(--mono);
		font-weight: 700;
		cursor: pointer;
	}
	.qty button.on {
		background: color-mix(in srgb, var(--oc) 30%, var(--raise));
		color: #fff;
	}
	.open-btn.paid:not(:disabled) {
		background: linear-gradient(180deg, #ffd84d, var(--gold) 60%);
		color: #1b1400;
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 45%),
			0 10px 30px rgb(245 197 24 / 30%);
	}
	.open-btn.gift:not(:disabled) {
		background: linear-gradient(180deg, #7ee0a4, #2fb36b 60%);
		color: #06210f;
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 45%),
			0 10px 30px rgb(47 179 107 / 35%);
	}
	.open-btn.gift .open-side {
		border-left-color: rgb(6 33 15 / 30%);
	}
	.event {
		margin: 0;
		padding: 4px 12px;
		border-radius: var(--r-pill);
		background: rgb(255 61 106 / 14%);
		border: 1px solid rgb(255 61 106 / 45%);
		color: #ffb3c2;
		font-size: 0.72rem;
		font-weight: 700;
	}
	.odds-list li.boosted b {
		color: var(--rc);
	}
	.open-btn.paid .open-side {
		border-left-color: rgb(27 20 0 / 30%);
	}
	.cap-dup {
		margin: 4px 0 0;
		font-size: 0.72rem;
		color: var(--gold);
	}
	.paid-overlay {
		position: fixed;
		inset: 0;
		z-index: 50;
		display: grid;
		place-items: center;
		padding: 16px;
		background: rgb(8 7 11 / 75%);
		backdrop-filter: blur(6px);
	}
	.paid-box {
		display: grid;
		gap: 10px;
		width: min(400px, 100%);
		padding: 22px;
		border-radius: var(--r-xl);
		background: var(--bg2);
		border: 1px solid rgb(245 197 24 / 35%);
		box-shadow: 0 30px 80px rgb(0 0 0 / 55%);
	}
	.paid-box h2 {
		margin: 0;
	}
	.paid-kicker {
		margin: 0;
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.12em;
		color: var(--gold);
	}
	.muted-line {
		margin: 0;
		color: var(--fg2);
		font-size: 0.9rem;
	}
	.balance {
		margin: 4px 0;
		font-size: 0.95rem;
	}
	.no-warn {
		display: flex;
		align-items: center;
		gap: 8px;
		font-size: 0.85rem;
		color: var(--fg2);
	}
	.no-warn input {
		width: 16px;
		height: 16px;
		accent-color: var(--gold);
	}
	.paid-actions {
		display: flex;
		justify-content: flex-end;
		align-items: center;
		gap: 10px;
		margin-top: 6px;
	}
	.odds a {
		color: var(--gold);
	}
	.chip.coins {
		color: var(--gold);
	}
	.summary-actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: center;
		gap: 10px;
	}

	/* ---------- Mise en scène des raretés ---------- */
	.fx-canvas {
		position: fixed;
		inset: 0;
		width: 100%;
		height: 100%;
		z-index: 6;
		pointer-events: none;
	}
	.vignette {
		position: fixed;
		inset: 0;
		z-index: 1;
		pointer-events: none;
		background: radial-gradient(ellipse at 50% 45%, transparent 25%, rgb(0 0 0 / 82%) 75%);
		opacity: 0;
		transition: opacity 0.35s ease;
	}
	.vignette.dark {
		opacity: 1;
	}
	.rflash {
		position: fixed;
		inset: 0;
		z-index: 7;
		pointer-events: none;
		mix-blend-mode: screen;
		animation: rflash 0.7s ease-out forwards;
	}
	.stage.shake1 {
		animation: cam1 0.55s cubic-bezier(0.36, 0.07, 0.19, 0.97);
	}
	.stage.shake2 {
		animation: cam2 0.75s cubic-bezier(0.36, 0.07, 0.19, 0.97);
	}
	.slot-card {
		position: relative;
	}
	.halo {
		position: absolute;
		inset: -22%;
		z-index: -1;
		border-radius: 50%;
		pointer-events: none;
		background: radial-gradient(
			closest-side,
			color-mix(in srgb, var(--hc) calc(var(--hi) * 100%), transparent),
			transparent 70%
		);
		filter: blur(6px);
		animation: halo 2.4s ease-in-out infinite;
	}
	.halo.rainbow {
		background:
			radial-gradient(closest-side, rgb(255 255 255 / 55%), transparent 70%),
			conic-gradient(#ff4d6d, #f5c518, #3fbf7f, #4dd6ff, #b072ff, #ff4d6d);
		mask: radial-gradient(closest-side, #000 30%, transparent 72%);
		animation:
			halo 2.4s ease-in-out infinite,
			spin 4s linear infinite;
	}
	.rays {
		position: absolute;
		left: 50%;
		top: 50%;
		width: 190%;
		aspect-ratio: 1;
		z-index: -1;
		pointer-events: none;
		border-radius: 50%;
		background: repeating-conic-gradient(
			from 0deg,
			color-mix(in srgb, var(--rc) 55%, transparent) 0deg 6deg,
			transparent 6deg 18deg
		);
		mask: radial-gradient(closest-side, #000 18%, transparent 70%);
		translate: -50% -50%;
		opacity: 0;
		transition: opacity 0.5s ease;
	}
	.rays.on {
		opacity: 1;
		animation:
			spin 60s linear infinite,
			breathe 2.8s ease-in-out infinite alternate;
	}
	.rays.rainbow.on {
		background: repeating-conic-gradient(
			from 0deg,
			#ff4d6d 0deg 5deg,
			transparent 5deg 12deg,
			#f5c518 12deg 17deg,
			transparent 17deg 24deg,
			#4dd6ff 24deg 29deg,
			transparent 29deg 36deg,
			#b072ff 36deg 41deg,
			transparent 41deg 48deg
		);
		animation:
			spin 18s linear infinite,
			breathe 2.8s ease-in-out infinite alternate;
	}
	.shake.tremble {
		animation: tremble 1.8s ease-in-out infinite;
	}
	.shake.quake {
		animation: quake 0.12s linear infinite;
	}
	.stamp {
		position: absolute;
		right: -14px;
		top: 18%;
		z-index: 3;
		width: 58px;
		height: 58px;
		display: grid;
		place-items: center;
		border-radius: 50%;
		font-family: var(--disp);
		font-weight: 800;
		font-size: 1.6rem;
		color: #fff;
		background: radial-gradient(
			circle at 40% 35%,
			color-mix(in srgb, var(--sc) 70%, #fff),
			var(--sc)
		);
		box-shadow:
			0 0 0 3px rgb(255 255 255 / 85%),
			0 0 0 5px var(--sc),
			0 8px 22px rgb(0 0 0 / 45%),
			0 0 30px var(--sc);
		rotate: -8deg;
		animation: stamp 0.5s cubic-bezier(0.2, 1.4, 0.4, 1) 0.15s both;
	}
	.banner {
		position: absolute;
		left: 50%;
		top: 46%;
		z-index: 4;
		width: 150vw;
		translate: -50% -50%;
		padding: 14px 0;
		text-align: center;
		pointer-events: none;
		background: linear-gradient(
			90deg,
			transparent,
			color-mix(in srgb, var(--bc) 55%, rgb(10 9 14 / 70%)) 30%,
			color-mix(in srgb, var(--bc) 55%, rgb(10 9 14 / 70%)) 70%,
			transparent
		);
		animation: band 2s ease forwards;
	}
	.banner span {
		display: inline-block;
		font-family: var(--disp);
		font-weight: 800;
		font-size: clamp(1.8rem, 6vw, 3rem);
		letter-spacing: 0.2em;
		text-transform: uppercase;
		color: #fff;
		text-shadow:
			0 0 18px var(--bc),
			0 4px 14px rgb(0 0 0 / 50%);
		animation: banner 2s cubic-bezier(0.2, 0.9, 0.3, 1.1) forwards;
	}
	.banner.t5 span {
		background: linear-gradient(90deg, #ff4d6d, #f5c518, #3fbf7f, #4dd6ff, #b072ff);
		background-clip: text;
		-webkit-background-clip: text;
		color: transparent;
		/* L'ombre de texte se verrait à travers le dégradé : on ombre le bloc à la place. */
		text-shadow: none;
		filter: drop-shadow(0 2px 4px rgb(0 0 0 / 70%)) drop-shadow(0 0 12px rgb(255 255 255 / 35%));
	}

	@keyframes rflash {
		from {
			opacity: 0.45;
		}
		to {
			opacity: 0;
		}
	}
	@keyframes cam1 {
		10%,
		90% {
			transform: translate(-2px, 1px);
		}
		25%,
		75% {
			transform: translate(5px, -3px);
		}
		40%,
		60% {
			transform: translate(-7px, 2px);
		}
		50% {
			transform: translate(6px, 4px);
		}
	}
	@keyframes cam2 {
		10%,
		90% {
			transform: translate(-4px, 2px) rotate(-0.3deg);
		}
		25%,
		75% {
			transform: translate(9px, -6px) rotate(0.4deg);
		}
		40%,
		60% {
			transform: translate(-12px, 5px) rotate(-0.5deg);
		}
		50% {
			transform: translate(10px, 8px) scale(1.01);
		}
	}
	@keyframes halo {
		50% {
			scale: 1.08;
		}
	}
	@keyframes spin {
		to {
			rotate: 360deg;
		}
	}
	@keyframes breathe {
		from {
			opacity: 0.55;
			scale: 0.94;
		}
		to {
			opacity: 0.95;
			scale: 1.05;
		}
	}
	@keyframes tremble {
		0%,
		70%,
		100% {
			transform: none;
		}
		74% {
			transform: rotate(-2.5deg) translateX(-3px);
		}
		78% {
			transform: rotate(2.5deg) translateX(3px);
		}
		82% {
			transform: rotate(-1.5deg);
		}
		86% {
			transform: rotate(1deg);
		}
	}
	@keyframes quake {
		0% {
			transform: translate(-3px, 1px) rotate(-1deg) scale(1.03);
		}
		50% {
			transform: translate(3px, -2px) rotate(1deg) scale(1.04);
		}
		100% {
			transform: translate(-2px, 2px) rotate(-0.5deg) scale(1.03);
		}
	}
	@keyframes stamp {
		from {
			opacity: 0;
			rotate: 20deg;
			scale: 3;
		}
	}
	@keyframes band {
		0% {
			opacity: 0;
			transform: scaleY(0.2);
		}
		12%,
		82% {
			opacity: 1;
			transform: scaleY(1);
		}
		100% {
			opacity: 0;
			transform: scaleY(0.9);
		}
	}
	@keyframes banner {
		0% {
			opacity: 0;
			transform: scale(2.4);
		}
		18% {
			opacity: 1;
			transform: scale(1);
		}
		80% {
			opacity: 1;
		}
		100% {
			opacity: 0;
			transform: scale(0.96) translateY(-16px);
		}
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
		.sky,
		.halo,
		.rays.on,
		.shake.tremble,
		.shake.quake,
		.stage.shake1,
		.stage.shake2 {
			animation: none;
		}
		.stage {
			transition: none;
		}
	}
</style>

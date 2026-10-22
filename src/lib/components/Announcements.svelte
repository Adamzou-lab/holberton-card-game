<script>
	import { fade } from 'svelte/transition';
	import MiniPack from '#lib/components/MiniPack.svelte';
	import { boosterOf, claimAnnouncement, game } from '#lib/game.svelte.js';

	// Annonces des événements : affichées à l'arrivée sur le site, et en direct si une annonce est
	// publiée pendant que le site est ouvert. Une annonce lue ne revient pas, sauf à la demande.

	const uid = $derived(game.session?.user.id ?? '');
	const storeKey = $derived(`hcg-annonces-vues:${uid}`);

	/** @param {string} key */
	function readSeen(key) {
		try {
			return new Set(JSON.parse(localStorage.getItem(key) ?? '[]'));
		} catch {
			return new Set();
		}
	}

	let seen = $state(/** @type {Set<string>} */ (new Set()));
	$effect(() => {
		seen = readSeen(storeKey);
	});

	const unseen = $derived(game.announcements.filter((a) => !seen.has(a.id)));
	// Partout, chez tout le monde ; seule une ouverture de booster en cours la fait patienter.
	const auto = $derived(unseen.length > 0 && !game.opening);
	const open = $derived(!!game.profile && (game.showAnnouncements || auto));
	const items = $derived(game.showAnnouncements ? game.announcements : unseen);
	// Les annonces avec cadeau en vedette, les autres en fil en dessous.
	const gifts = $derived(items.filter((a) => a.gift_boosters > 0));
	const news = $derived(items.filter((a) => a.gift_boosters <= 0));
	// Le booster offert s'ouvre par défaut dans le booster Holberton.
	const pack = $derived(boosterOf('holberton'));

	let busy = $state(/** @type {string | null} */ (null));
	let errors = $state(/** @type {Record<string, string>} */ ({}));

	/** @param {string} id */
	async function claim(id) {
		busy = id;
		errors = { ...errors, [id]: '' };
		try {
			await claimAnnouncement(id);
		} catch (e) {
			errors = { ...errors, [id]: /** @type {Error} */ (e).message };
		} finally {
			busy = null;
		}
	}

	function close() {
		const next = new Set([...seen, ...items.map((a) => a.id)]);
		seen = next;
		try {
			localStorage.setItem(storeKey, JSON.stringify([...next]));
		} catch {
			// Stockage indisponible : l'annonce reviendra à la prochaine visite.
		}
		game.showAnnouncements = false;
	}

	function onKey(/** @type {KeyboardEvent} */ e) {
		if (open && e.key === 'Escape') close();
	}

	/** @param {string | null} iso */
	const until = (iso) =>
		iso
			? new Date(iso).toLocaleString('fr-FR', {
					weekday: 'long',
					day: 'numeric',
					month: 'long',
					hour: '2-digit',
					minute: '2-digit'
				})
			: '';
</script>

<svelte:window onkeydown={onKey} />

{#if open && items.length}
	<div
		class="overlay"
		transition:fade={{ duration: 180 }}
		onclick={(e) => e.target === e.currentTarget && close()}
		role="presentation"
	>
		<div class="box" role="dialog" aria-modal="true" aria-labelledby="annonces-titre">
			<header class="head">
				<span class="logo" aria-hidden="true"></span>
				<div class="head-text">
					<p class="kicker mono">
						{items.length} annonce{items.length > 1 ? 's' : ''}
					</p>
					<h2 id="annonces-titre">Quoi de neuf</h2>
				</div>
				<button class="x" onclick={close} aria-label="Fermer les annonces">
					<svg viewBox="0 0 24 24" aria-hidden="true">
						<path d="M6 6l12 12M18 6L6 18" />
					</svg>
				</button>
			</header>

			<div class="scroll">
				{#each gifts as a, i (a.id)}
					<section class="gift" style:--i={i}>
						<div class="pack" aria-hidden="true">
							<div class="pack-float">
								<MiniPack
									color={pack?.color ?? '#e1003c'}
									name={pack?.name ?? 'Holberton'}
									count={game.boosterSize}
								/>
							</div>
							<span class="plus mono">+{a.gift_boosters}</span>
						</div>
						<div class="gift-text">
							<p class="tag mono">
								<svg viewBox="0 0 24 24" aria-hidden="true">
									<path d="M4 11h16v9H4zM3 7h18v4H3zM12 7v13M12 7c-2-4-6-3-5 0M12 7c2-4 6-3 5 0" />
								</svg>
								Cadeau
							</p>
							<h3>{a.title}</h3>
							{#if a.body}<p class="body">{a.body}</p>{/if}
							{#if a.claimed}
								<p class="claimed">
									<svg viewBox="0 0 24 24" aria-hidden="true"
										><path d="M5 12.5l4.5 4.5L19 7.5" /></svg
									>
									{a.gift_boosters > 1 ? 'Boosters récupérés' : 'Booster récupéré'}
								</p>
								<a class="btn cta" href="/booster" onclick={close}>Ouvrir maintenant</a>
							{:else}
								<button class="btn cta gold" disabled={busy === a.id} onclick={() => claim(a.id)}>
									{busy === a.id
										? 'Récupération...'
										: a.gift_boosters > 1
											? `Récupérer mes ${a.gift_boosters} boosters`
											: 'Récupérer mon booster'}
								</button>
							{/if}
							{#if errors[a.id]}<p class="error" role="alert">{errors[a.id]}</p>{/if}
							{#if a.ends_at && !a.claimed}
								<p class="until mono">À récupérer avant {until(a.ends_at)}</p>
							{/if}
						</div>
					</section>
				{/each}

				{#if news.length}
					<ol class="news">
						{#each news as a, i (a.id)}
							<li style:--i={i + gifts.length}>
								<span class="dot" aria-hidden="true"></span>
								<div class="news-text">
									<h3>{a.title}</h3>
									{#if a.body}<p class="body">{a.body}</p>{/if}
									{#if a.ends_at}<p class="until mono">Jusqu'au {until(a.ends_at)}</p>{/if}
								</div>
							</li>
						{/each}
					</ol>
				{/if}
			</div>

			<footer class="foot">
				<button class="btn ok" onclick={close}>J'ai compris</button>
			</footer>
		</div>
	</div>
{/if}

<style>
	.overlay {
		position: fixed;
		inset: 0;
		z-index: 60;
		display: grid;
		place-items: center;
		padding: 16px;
		background:
			radial-gradient(ellipse 60% 45% at 50% 40%, rgb(225 0 60 / 16%), transparent 70%),
			rgb(8 7 11 / 80%);
		backdrop-filter: blur(8px);
	}
	.box {
		position: relative;
		display: grid;
		grid-template-rows: auto minmax(0, 1fr) auto;
		width: min(500px, 100%);
		max-height: min(760px, calc(100dvh - 32px));
		overflow: hidden;
		border-radius: 22px;
		background:
			radial-gradient(ellipse 90% 140px at 50% 0%, rgb(225 0 60 / 22%), transparent),
			linear-gradient(180deg, #17141c, var(--bg2) 220px);
		border: 1px solid rgb(255 255 255 / 8%);
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 6%),
			0 40px 90px rgb(0 0 0 / 60%),
			0 0 0 1px rgb(225 0 60 / 18%),
			0 0 80px rgb(225 0 60 / 14%);
		animation: pop 0.38s cubic-bezier(0.2, 0.9, 0.3, 1.2);
	}
	.box::before {
		content: '';
		position: absolute;
		inset: 0 0 auto;
		height: 2px;
		background: linear-gradient(
			90deg,
			transparent,
			var(--acc2),
			var(--gold),
			var(--acc2),
			transparent
		);
		opacity: 0.8;
	}

	/* En-tête */
	.head {
		display: flex;
		align-items: center;
		gap: 14px;
		padding: 20px 20px 14px;
	}
	.logo {
		flex: none;
		width: 44px;
		height: 44px;
		border-radius: 13px;
		background:
			url('/brand/hippocampe.avif') center / 62% no-repeat,
			linear-gradient(150deg, var(--acc2), var(--acc) 50%, var(--acc-deep));
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 25%),
			0 8px 22px rgb(225 0 60 / 35%);
	}
	.head-text {
		flex: 1;
		min-width: 0;
	}
	.kicker {
		margin: 0 0 2px;
		font-size: 0.68rem;
		text-transform: uppercase;
		letter-spacing: 0.16em;
		color: var(--acc2);
	}
	h2 {
		margin: 0;
		font-family: var(--disp);
		font-size: 1.55rem;
		font-weight: 800;
		letter-spacing: -0.02em;
		line-height: 1.1;
	}
	.x {
		flex: none;
		display: grid;
		place-items: center;
		width: 36px;
		height: 36px;
		padding: 0;
		border: 1px solid var(--line2);
		border-radius: 50%;
		background: rgb(255 255 255 / 4%);
		color: var(--fg2);
		cursor: pointer;
		transition:
			background 0.15s,
			color 0.15s,
			transform 0.15s;
	}
	.x:hover {
		background: rgb(255 255 255 / 9%);
		color: var(--fg);
		transform: rotate(90deg);
	}
	.x svg,
	.tag svg,
	.claimed svg {
		width: 16px;
		height: 16px;
		fill: none;
		stroke: currentColor;
		stroke-width: 2;
		stroke-linecap: round;
		stroke-linejoin: round;
	}

	.scroll {
		display: flex;
		flex-direction: column;
		gap: 14px;
		padding: 4px 20px 6px;
		overflow-y: auto;
		overscroll-behavior: contain;
	}

	/* Cadeau en vedette */
	.gift {
		position: relative;
		display: grid;
		grid-template-columns: 96px 1fr;
		gap: 18px;
		align-items: center;
		padding: 18px;
		border-radius: 18px;
		background:
			radial-gradient(circle at 15% 50%, rgb(245 197 24 / 16%), transparent 60%),
			linear-gradient(160deg, rgb(245 197 24 / 9%), rgb(255 255 255 / 2%));
		border: 1px solid rgb(245 197 24 / 35%);
		box-shadow: inset 0 1px 0 rgb(255 230 140 / 12%);
		overflow: hidden;
		animation: rise 0.5s cubic-bezier(0.2, 0.8, 0.3, 1) both;
		animation-delay: calc(120ms + var(--i) * 70ms);
	}
	.gift::after {
		content: '';
		position: absolute;
		inset: -1px;
		border-radius: inherit;
		background: linear-gradient(
			115deg,
			transparent 35%,
			rgb(255 230 140 / 14%) 48%,
			transparent 60%
		);
		background-size: 250% 100%;
		animation: sheen 4.5s ease-in-out infinite;
		pointer-events: none;
	}
	.pack {
		position: relative;
		width: 96px;
	}
	.pack-float {
		transform: rotate(-7deg);
		filter: drop-shadow(0 10px 18px rgb(225 0 60 / 30%));
		animation: float 3.6s ease-in-out infinite;
	}
	.plus {
		position: absolute;
		top: -6px;
		right: -10px;
		padding: 4px 8px;
		border-radius: var(--r-pill);
		background: linear-gradient(180deg, #ffe073, var(--gold));
		color: #1b1400;
		font-size: 0.8rem;
		font-weight: 800;
		box-shadow: 0 4px 14px rgb(245 197 24 / 45%);
	}
	.gift-text {
		position: relative;
		z-index: 1;
		display: grid;
		gap: 8px;
		min-width: 0;
	}
	.tag {
		display: inline-flex;
		align-items: center;
		gap: 6px;
		margin: 0;
		font-size: 0.68rem;
		text-transform: uppercase;
		letter-spacing: 0.14em;
		color: var(--gold);
	}
	.tag svg {
		width: 14px;
		height: 14px;
	}
	h3 {
		margin: 0;
		font-size: 1.08rem;
		font-weight: 750;
		line-height: 1.25;
	}
	.gift h3 {
		font-size: 1.22rem;
	}
	.body {
		margin: 0;
		color: var(--fg2);
		font-size: 0.93rem;
		line-height: 1.55;
		white-space: pre-line;
		overflow-wrap: anywhere;
	}
	.cta {
		justify-self: start;
		margin-top: 4px;
		text-decoration: none;
	}
	.cta.gold {
		background: linear-gradient(180deg, #ffe073, var(--gold) 60%, #d9a800);
		color: #1b1400;
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 45%),
			0 8px 22px rgb(245 197 24 / 28%);
	}
	.claimed {
		display: inline-flex;
		align-items: center;
		gap: 6px;
		margin: 0;
		color: #9fe0b4;
		font-size: 0.88rem;
		font-weight: 650;
	}
	.until {
		margin: 0;
		font-size: 0.68rem;
		color: var(--mut);
	}
	.error {
		margin: 0;
		color: #ff8fa3;
		font-size: 0.85rem;
	}

	/* Fil des autres annonces */
	.scroll > * {
		flex: none;
	}
	.news {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
	}
	.news li {
		position: relative;
		display: grid;
		grid-template-columns: 22px 1fr;
		gap: 12px;
		padding: 12px 4px 14px 0;
		animation: rise 0.5s cubic-bezier(0.2, 0.8, 0.3, 1) both;
		animation-delay: calc(120ms + var(--i) * 70ms);
	}
	.news li + li {
		border-top: 1px solid rgb(255 255 255 / 5%);
	}
	/* Trait du fil entre les pastilles. */
	.news li:not(:last-child)::before {
		content: '';
		position: absolute;
		left: 10px;
		top: 30px;
		bottom: -14px;
		width: 2px;
		background: linear-gradient(180deg, rgb(225 0 60 / 35%), rgb(225 0 60 / 6%));
	}
	.dot {
		position: relative;
		z-index: 1;
		width: 12px;
		height: 12px;
		margin: 5px 0 0 5px;
		border-radius: 50%;
		background: var(--acc);
		box-shadow:
			0 0 0 4px rgb(225 0 60 / 15%),
			0 0 14px rgb(225 0 60 / 60%);
	}
	.news-text {
		display: grid;
		gap: 5px;
		min-width: 0;
	}

	/* Pied */
	.foot {
		padding: 14px 20px 20px;
		background: linear-gradient(180deg, transparent, rgb(0 0 0 / 18%));
		border-top: 1px solid rgb(255 255 255 / 5%);
	}
	.ok {
		width: 100%;
		justify-content: center;
	}

	@keyframes pop {
		from {
			opacity: 0;
			transform: translateY(14px) scale(0.95);
		}
	}
	@keyframes rise {
		from {
			opacity: 0;
			transform: translateY(12px);
		}
	}
	@keyframes float {
		50% {
			transform: rotate(-4deg) translateY(-5px);
		}
	}
	@keyframes sheen {
		0%,
		55% {
			background-position: 120% 0;
		}
		100% {
			background-position: -120% 0;
		}
	}

	/* Téléphone : la fenêtre monte du bas de l'écran. */
	@media (max-width: 560px) {
		.overlay {
			place-items: end center;
			padding: 0;
		}
		.box {
			width: 100%;
			max-height: 88dvh;
			border-radius: 22px 22px 0 0;
			animation-name: sheet;
		}
		.head {
			padding: 18px 16px 12px;
		}
		.scroll {
			padding: 4px 16px 6px;
		}
		.foot {
			padding: 12px 16px calc(16px + env(safe-area-inset-bottom));
		}
		.gift {
			grid-template-columns: 72px 1fr;
			gap: 14px;
			padding: 16px 14px;
		}
		.pack {
			width: 72px;
		}
	}
	@keyframes sheet {
		from {
			transform: translateY(100%);
		}
	}

	@media (prefers-reduced-motion: reduce) {
		.box,
		.gift,
		.news li,
		.pack-float,
		.gift::after {
			animation: none;
		}
	}
</style>

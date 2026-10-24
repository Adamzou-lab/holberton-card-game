<script>
	import { formatCoins } from '#lib/coins.js';
	import { beforeNavigate, goto } from '$app/navigation';
	import { page, updated } from '$app/state';
	import favicon from '#lib/assets/favicon.svg';
	import Announcements from '#lib/components/Announcements.svelte';
	import Notifications from '#lib/components/Notifications.svelte';
	import {
		game,
		refreshAnnouncements,
		refreshNotifications,
		refreshPendingTrades,
		signOut,
		startGame
	} from '#lib/game.svelte.js';
	import { isMuted, setMuted } from '#lib/sfx.js';

	let { children } = $props();
	let muted = $state(isMuted());

	startGame();

	// Nouvelle version du site en ligne : la page se recharge d'elle-même dès que c'est sans risque.
	// Jamais pendant un tirage, une fenêtre ouverte (offre en cours, annonces) ou sur l'admin : là,
	// on réessaie chaque minute, et au plus tard au prochain changement de page.
	function reloadIfIdle() {
		if (!updated.current || game.keepPage) return;
		if (page.url.pathname.startsWith('/admin')) return;
		if (document.querySelector('[aria-modal="true"]')) return;
		location.reload();
	}
	$effect(reloadIfIdle);
	beforeNavigate(({ willUnload, to }) => {
		// Pendant un tirage, la page Booster bloque elle-même la navigation : on la laisse faire.
		if (updated.current && !game.opening && !willUnload && to?.url) location.href = to.url.href;
	});

	// Pastille des offres reçues : à chaque changement de page et toutes les minutes.
	// Le son a pu être coupé sur la page Booster : on relit le réglage en changeant de page.
	$effect(() => {
		page.url.pathname;
		muted = isMuted();
		if (game.session) refreshPendingTrades();
	});
	$effect(() => {
		if (!game.session) return;
		// Les annonces programmées (qui commencent plus tard) apparaissent ainsi dans la minute.
		const timer = setInterval(() => {
			refreshPendingTrades();
			refreshAnnouncements();
			refreshNotifications();
			reloadIfIdle();
		}, 60_000);
		return () => clearInterval(timer);
	});

	const publicRoutes = ['/', '/auth/callback'];
	// Pages en plein écran : elles ont leur propre barre.
	const immersiveRoutes = ['/booster'];
	const immersive = $derived(immersiveRoutes.includes(page.url.pathname));
	const links = [
		{ href: '/booster', label: 'Booster' },
		{ href: '/collection', label: 'Collection' }
	];

	$effect(() => {
		if (game.ready && !game.session && !publicRoutes.includes(page.url.pathname)) goto('/');
	});

	function toggleSound() {
		muted = !muted;
		setMuted(muted);
	}

	async function logout() {
		await signOut();
		goto('/');
	}
</script>

<svelte:head>
	<link rel="icon" href={favicon} />
	<title>Holberton's Card Game</title>
</svelte:head>

{#if game.session && game.profile && !immersive}
	<header class="nav">
		<a class="brand" href="/">
			<span class="mark"><span class="seahorse"></span></span>
			<span class="brand-name">Holberton's <em>Card Game</em></span>
		</a>
		<nav>
			{#each links as link (link.href)}
				<a href={link.href} class:active={page.url.pathname === link.href}>{link.label}</a>
			{/each}
			<a href="/echanges" class:active={page.url.pathname === '/echanges'}>
				Échanges
				{#if game.pendingTrades}<span class="pending mono" title="Offres reçues en attente"
						>{game.pendingTrades}</span
					>{/if}
			</a>
			<a href="/amis" class:active={page.url.pathname === '/amis'}>
				Amis
				{#if game.pendingFriends}<span class="pending mono" title="Demandes d'ami reçues"
						>{game.pendingFriends}</span
					>{/if}
			</a>
			{#if game.profile.is_admin}
				<a href="/admin" class:active={page.url.pathname === '/admin'}>Admin</a>
			{/if}
		</nav>
		<div class="me">
			<a
				class="coins mono"
				href="/collection"
				title="Hippo Coins : recycle tes doublons pour en gagner"
				>{formatCoins(game.profile.hippo_coins)}</a
			>
			<button class="chip" onclick={toggleSound} aria-pressed={!muted}>
				{muted ? 'son off' : 'son on'}
			</button>
			{#if game.profile.avatar_url}
				<img class="avatar" src={game.profile.avatar_url} alt="" />
			{/if}
			<span class="name">{game.profile.username}</span>
			<button class="chip" onclick={logout}>déconnexion</button>
		</div>
	</header>
{/if}

{#if game.session}
	<Announcements />
	<Notifications />
{/if}

{#if game.loadError}
	<div class="load-error" role="alert">
		<span>{game.loadError} Vérifie ta connexion, puis réessaie.</span>
		<button class="chip" onclick={() => location.reload()}>réessayer</button>
	</div>
{/if}

<main>
	{#if game.ready}
		{@render children()}
	{:else}
		<div class="boot" aria-label="Chargement"><b><span class="seahorse"></span></b></div>
	{/if}
</main>

<style>
	/* Base Kyara (fond encre, panneaux, étiquettes en chasse fixe) aux couleurs de Holberton. */
	:global(:root) {
		color-scheme: dark;
		--bg: #0e0d12;
		--bg2: #121117;
		--panel: #15141a;
		--panel2: #17161d;
		--raise: #1e1c26;
		--line: #25232c;
		--line2: #2e2b36;
		--fg: #edeae4;
		--fg2: #b7b2bd;
		--mut: #8a8590;
		--dim: #5a5662;
		--acc: #e1003c;
		--acc2: #ff3d6a;
		--acc-deep: #840124;
		--acc-soft: rgb(225 0 60 / 12%);
		--gold: #f5c518;
		--gold-soft: rgb(245 197 24 / 12%);
		--teal: #78cdd2;
		--r-sm: 6px;
		--r-md: 10px;
		--r-lg: 14px;
		--r-xl: 18px;
		--r-pill: 999px;
		--disp: 'Host Grotesk', system-ui, sans-serif;
		--body: 'Host Grotesk', system-ui, sans-serif;
		--mono: 'JetBrains Mono', ui-monospace, monospace;
		--pixel: 'Press Start 2P', var(--mono);
		/* Alias utilisés par les pages */
		--accent: var(--acc);
		--muted: var(--fg2);
	}
	:global(*) {
		box-sizing: border-box;
	}
	:global(body) {
		margin: 0;
		min-height: 100vh;
		background:
			radial-gradient(ellipse 80% 50% at 50% -10%, rgb(225 0 60 / 18%), transparent 70%),
			radial-gradient(circle at 100% 100%, rgb(120 205 210 / 5%), transparent 40%), var(--bg);
		background-attachment: fixed;
		color: var(--fg);
		font-family: var(--body);
		-webkit-font-smoothing: antialiased;
	}
	:global(h1, h2, h3) {
		font-family: var(--disp);
		font-weight: 800;
		letter-spacing: -0.02em;
	}
	:global(a) {
		color: inherit;
	}
	:global(.mono) {
		font-family: var(--mono);
	}

	/* Hippocampe Holberton : silhouette utilisée comme masque, colorée par le fond. */
	:global(.seahorse) {
		display: block;
		aspect-ratio: 520 / 1074;
		background: currentColor;
		-webkit-mask: url('/brand/hippocampe.avif') center / contain no-repeat;
		mask: url('/brand/hippocampe.avif') center / contain no-repeat;
	}

	:global(.btn) {
		display: inline-flex;
		align-items: center;
		justify-content: center;
		gap: 8px;
		padding: 12px 22px;
		border: 0;
		border-radius: var(--r-md);
		background: linear-gradient(180deg, var(--acc2), var(--acc) 55%);
		color: #fff;
		font: inherit;
		font-family: var(--disp);
		font-weight: 800;
		letter-spacing: 0.01em;
		text-decoration: none;
		cursor: pointer;
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 25%),
			0 8px 24px rgb(225 0 60 / 30%);
		transition:
			transform 0.15s,
			filter 0.15s;
	}
	:global(.btn:hover:not(:disabled)) {
		transform: translateY(-1px);
		filter: brightness(1.08);
	}
	:global(.btn:disabled) {
		opacity: 0.45;
		cursor: not-allowed;
		box-shadow: none;
	}
	:global(.btn.ghost) {
		background: var(--panel2);
		border: 1px solid var(--line2);
		box-shadow: none;
		color: var(--fg);
	}
	:global(.btn.ghost:hover:not(:disabled)) {
		border-color: var(--dim);
	}

	.nav {
		position: sticky;
		top: 0;
		z-index: 10;
		display: flex;
		align-items: center;
		flex-wrap: wrap;
		gap: 20px;
		padding: 12px 24px;
		border-bottom: 1px solid var(--line);
		background: rgb(14 13 18 / 82%);
		backdrop-filter: blur(10px);
	}
	.brand {
		display: flex;
		align-items: center;
		gap: 10px;
		text-decoration: none;
	}
	.mark {
		width: 34px;
		height: 34px;
		display: grid;
		place-items: center;
		border-radius: var(--r-md);
		background: var(--acc);
		color: #fff;
		transform: rotate(-4deg);
		box-shadow:
			0 0 0 3px var(--bg),
			0 0 0 4px rgb(245 197 24 / 55%);
	}
	.mark .seahorse {
		height: 24px;
	}
	.brand-name {
		font-family: var(--disp);
		font-weight: 800;
		letter-spacing: -0.01em;
	}
	.brand-name em {
		font-style: normal;
		color: var(--acc2);
	}
	nav {
		display: flex;
		gap: 4px;
	}
	nav a {
		padding: 7px 12px;
		border-radius: var(--r-pill);
		text-decoration: none;
		font-weight: 700;
		font-size: 0.92rem;
		color: var(--fg2);
	}
	nav a:hover {
		color: var(--fg);
		background: var(--panel2);
	}
	nav a.active {
		color: var(--fg);
		background: var(--raise);
		box-shadow: inset 0 0 0 1px var(--line2);
	}
	.pending {
		margin-left: 4px;
		padding: 0 6px;
		border-radius: var(--r-pill);
		background: var(--acc);
		color: #fff;
		font-size: 0.68rem;
		font-weight: 700;
	}
	.me {
		margin-left: auto;
		display: flex;
		align-items: center;
		gap: 10px;
	}
	.avatar {
		width: 28px;
		height: 28px;
		border-radius: 50%;
		box-shadow: 0 0 0 2px var(--line2);
	}
	.name {
		font-weight: 700;
	}
	.chip {
		padding: 5px 10px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--mut);
		font-family: var(--mono);
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		cursor: pointer;
	}
	.chip:hover {
		color: var(--fg);
		border-color: var(--dim);
	}

	main {
		padding: 32px 16px 64px;
		max-width: 1100px;
		margin: 0 auto;
	}

	.load-error {
		/* Au-dessus de la scène plein écran de la page Booster. */
		position: relative;
		z-index: 30;
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: center;
		gap: 10px;
		padding: 10px 16px;
		background: rgb(225 0 60 / 14%);
		border-bottom: 1px solid rgb(225 0 60 / 40%);
		color: #ffb3c2;
		font-size: 0.88rem;
	}
	.coins {
		padding: 5px 11px;
		border-radius: var(--r-pill);
		border: 1px solid rgb(245 197 24 / 40%);
		background: var(--gold-soft);
		color: var(--gold);
		font-size: 0.72rem;
		font-weight: 700;
		text-decoration: none;
		white-space: nowrap;
	}
	.boot {
		display: grid;
		place-items: center;
		min-height: 60vh;
	}
	.boot b {
		width: 64px;
		height: 64px;
		display: grid;
		place-items: center;
		border-radius: 16px;
		background: var(--acc);
		color: #fff;
		transform: rotate(-4deg);
		box-shadow:
			0 0 0 5px var(--bg),
			0 0 0 7px var(--gold),
			0 0 50px rgb(225 0 60 / 45%);
		animation: breathe 1.4s ease-in-out infinite;
	}
	.boot .seahorse {
		height: 44px;
	}
	@keyframes breathe {
		50% {
			transform: rotate(-4deg) scale(0.92);
			opacity: 0.8;
		}
	}

	@media (max-width: 640px) {
		.nav {
			gap: 10px;
			padding: 10px 16px;
		}
		.name,
		.brand-name {
			display: none;
		}
		/* Les onglets défilent plutôt que d'élargir la page sur petit écran. */
		nav {
			max-width: 100%;
			overflow-x: auto;
			scrollbar-width: none;
		}
		nav a {
			flex: none;
		}
	}
	@media (prefers-reduced-motion: reduce) {
		.boot b {
			animation: none;
		}
	}
</style>

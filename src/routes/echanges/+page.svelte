<script>
	import { untrack } from 'svelte';
	import { fade, fly, scale } from 'svelte/transition';
	import { cubicOut } from 'svelte/easing';
	import Card from '#lib/components/Card.svelte';
	import TradeComposer from '#lib/components/TradeComposer.svelte';
	import { splitFriendships } from '#lib/friend-logic.js';
	import { loadFriendships } from '#lib/friends.js';
	import { timeAgo } from '#lib/format.js';
	import { game, refreshPendingTrades, withImageUrls } from '#lib/game.svelte.js';
	import { sfx } from '#lib/sfx.js';
	import { isStillValid, viewOf } from '#lib/trade-logic.js';
	import { cancelTrade, loadTrades, respondTrade } from '#lib/trades.js';

	/** @typedef {import('#lib/trade-logic.js').Trade} Trade */

	const uid = $derived(game.session?.user.id ?? '');
	let tab = $state(/** @type {'received' | 'sent' | 'history'} */ ('received'));
	let trades = $state(/** @type {Trade[]} */ ([]));
	let urls = $state(/** @type {Map<string, string | null | undefined>} */ (new Map()));
	let loading = $state(true);
	let busy = $state(/** @type {string | null} */ (null));
	let error = $state('');
	let loadFailed = $state(false);
	let notice = $state('');
	/** @type {{ partner: string, cards: any[] } | null} */
	let celebration = $state(null);

	let friends = $state(/** @type {import('#lib/friend-logic.js').PlayerRef[]} */ ([]));
	let composeWith = $state(/** @type {import('#lib/friend-logic.js').PlayerRef | null} */ (null));

	async function load() {
		error = '';
		loadFailed = false;
		try {
			const [list, rows] = await Promise.all([loadTrades(), loadFriendships()]);
			friends = splitFriendships(rows, uid).friends.map((f) => f.player);
			const cards = list.flatMap((t) =>
				t.trade_items.map((i) => i.user_cards?.cards).filter(Boolean)
			);
			const signed = await withImageUrls(/** @type {any[]} */ (cards));
			urls = new Map(signed.map((c) => [c.id, c.image_url]));
			trades = list;
		} catch (e) {
			error = /** @type {Error} */ (e).message;
			loadFailed = true;
		} finally {
			loading = false;
		}
		refreshPendingTrades();
	}

	$effect(() => {
		if (uid) load();
	});

	// Une nouvelle offre arrive (pastille mise à jour chaque minute) : on recharge la liste.
	let seenPending = -1;
	$effect(() => {
		const n = game.pendingTrades;
		if (seenPending >= 0 && n !== seenPending) untrack(load);
		seenPending = n;
	});

	const received = $derived(trades.filter((t) => t.status === 'pending' && t.recipient_id === uid));
	const sent = $derived(trades.filter((t) => t.status === 'pending' && t.proposer_id === uid));
	const history = $derived(trades.filter((t) => t.status !== 'pending'));
	const shown = $derived(tab === 'received' ? received : tab === 'sent' ? sent : history);

	/** @param {any} c */
	const withUrl = (c) => ({ ...c, image_url: urls.get(c.id) });

	const statusLabel = {
		accepted: 'accepté',
		declined: 'refusé',
		cancelled: 'annulé',
		invalid: 'plus valable',
		pending: 'en attente'
	};

	/** @param {Trade} t @param {boolean} accept */
	async function respond(t, accept) {
		busy = t.id;
		error = '';
		let failure = '';
		try {
			const result = await respondTrade(t.id, accept);
			if (result === 'accepted') {
				const v = viewOf(t, uid);
				sfx.reveal(2);
				celebration = { partner: v.partner.username, cards: v.get.map(withUrl) };
			} else if (result === 'invalid') {
				notice = "Cet échange n'est plus valable : une des cartes a changé de main entre-temps.";
			} else {
				notice = 'Offre refusée.';
			}
		} catch (e) {
			failure = /** @type {Error} */ (e).message;
		}
		// Même en cas d'échec (offre déjà annulée par exemple), on recharge pour coller au serveur.
		await load();
		if (failure) error = failure;
		busy = null;
	}

	/** @param {Trade} t */
	async function cancel(t) {
		busy = t.id;
		let failure = '';
		try {
			await cancelTrade(t.id);
			notice = 'Offre annulée.';
		} catch (e) {
			failure = /** @type {Error} */ (e).message;
		}
		await load();
		if (failure) error = failure;
		busy = null;
	}
</script>

<svelte:head>
	<title>Échanges | Holberton's Card Game</title>
</svelte:head>

<section class="page">
	<header class="head">
		<div>
			<p class="kicker mono">Entre joueurs</p>
			<h1>Échanges</h1>
		</div>
		<div class="tabs" role="tablist">
			<button
				role="tab"
				aria-selected={tab === 'received'}
				class:on={tab === 'received'}
				onclick={() => (tab = 'received')}
			>
				Reçus {#if received.length}<span class="badge mono">{received.length}</span>{/if}
			</button>
			<button
				role="tab"
				aria-selected={tab === 'sent'}
				class:on={tab === 'sent'}
				onclick={() => (tab = 'sent')}
			>
				Envoyés <span class="mono dim">{sent.length}</span>
			</button>
			<button
				role="tab"
				aria-selected={tab === 'history'}
				class:on={tab === 'history'}
				onclick={() => (tab = 'history')}
			>
				Historique
			</button>
		</div>
	</header>

	<div class="finder">
		<p class="mono finder-title">Échanger avec un ami</p>
		{#if friends.length}
			<div class="friends">
				{#each friends as f (f.id)}
					<button class="friend" onclick={() => (composeWith = f)}>
						{#if f.avatar_url}<img src={f.avatar_url} alt="" />{:else}<span class="avatar-fallback"
								>{f.username.charAt(0)}</span
							>{/if}
						{f.username}
					</button>
				{/each}
			</div>
		{:else if !loading}
			<p class="muted small">
				Les échanges se font entre amis. <a href="/amis">Ajoute un ami avec son pseudo</a>.
			</p>
		{/if}
		<p class="muted small">
			Astuce : dans ta collection, le bouton « Qui l'a ? » sur une carte manquante montre qui la
			possède.
		</p>
	</div>

	{#if error}<p class="msg error" role="alert">{error}</p>{/if}
	{#if notice}
		<p class="msg ok" role="status">
			{notice} <button class="link" onclick={() => (notice = '')}>fermer</button>
		</p>
	{/if}

	{#if loading}
		<p class="muted">Chargement...</p>
	{:else if loadFailed}
		<p class="muted empty">Tes échanges n'ont pas pu être chargés.</p>
	{:else if !shown.length}
		<p class="muted empty">
			{tab === 'received'
				? 'Aucune offre reçue pour le moment.'
				: tab === 'sent'
					? "Tu n'as aucune offre en attente."
					: 'Aucun échange terminé.'}
		</p>
	{:else}
		<div class="list">
			{#each shown as t (t.id)}
				{@const v = viewOf(t, uid)}
				{@const valid = t.status !== 'pending' || isStillValid(t)}
				<article class="trade" class:stale={!valid} in:fly={{ y: 12, duration: 200 }}>
					<header class="trade-head">
						<a class="partner" href="/joueur/{v.partner.id}">
							{#if v.partner.avatar_url}<img src={v.partner.avatar_url} alt="" />{:else}<span
									class="avatar-fallback">{v.partner.username.charAt(0)}</span
								>{/if}
							<span>
								<strong>{v.partner.username}</strong>
								<small class="mono">
									{v.incoming ? 'te propose' : 'tu as proposé'}{v.gift
										? ' un cadeau'
										: ' un échange'} ·
									{timeAgo(t.created_at)}
								</small>
							</span>
						</a>
						{#if t.status !== 'pending'}
							<span class="status mono s-{t.status}"
								>{statusLabel[/** @type {keyof typeof statusLabel} */ (t.status)]}</span
							>
						{:else if !valid}
							<span class="status mono s-invalid">plus valable</span>
						{/if}
					</header>

					<div class="sides">
						<div class="side">
							<p class="side-label mono">Tu donnes</p>
							<div class="cards">
								{#each v.give as c, i (i)}
									<Card card={withUrl(c)} size="xs" interactive={false} />
								{:else}
									<span class="muted small">rien</span>
								{/each}
							</div>
						</div>
						<span class="arrow" aria-hidden="true">⇄</span>
						<div class="side">
							<p class="side-label mono">Tu reçois</p>
							<div class="cards">
								{#each v.get as c, i (i)}
									<Card card={withUrl(c)} size="xs" interactive={false} />
								{:else}
									<span class="muted small">rien</span>
								{/each}
							</div>
						</div>
					</div>

					{#if t.status === 'pending'}
						<footer class="actions">
							{#if !valid}
								<span class="muted small">Une des cartes a changé de main depuis l'offre.</span>
							{/if}
							{#if v.incoming}
								<button class="btn ghost" disabled={busy === t.id} onclick={() => respond(t, false)}
									>Refuser</button
								>
								{#if valid}
									<button class="btn" disabled={busy === t.id} onclick={() => respond(t, true)}>
										{v.gift ? 'Accepter le cadeau' : "Accepter l'échange"}
									</button>
								{/if}
							{:else}
								<button class="btn ghost" disabled={busy === t.id} onclick={() => cancel(t)}
									>Annuler l'offre</button
								>
							{/if}
						</footer>
					{/if}
				</article>
			{/each}
		</div>
	{/if}
</section>

{#if composeWith}
	<TradeComposer
		partner={composeWith}
		onclose={() => (composeWith = null)}
		onsent={(gift) => {
			notice = gift ? 'Cadeau envoyé.' : 'Offre envoyée.';
			composeWith = null;
			tab = 'sent';
			load();
		}}
	/>
{/if}

{#if celebration}
	<div class="overlay" transition:fade={{ duration: 200 }}>
		<div class="celebrate" in:scale={{ duration: 300, start: 0.9 }}>
			<p class="kicker mono">Échange réussi</p>
			<h2>Tu reçois de {celebration.partner}</h2>
			<div class="received">
				{#each celebration.cards as c, i (i)}
					<div in:fly={{ y: 80, delay: 150 + i * 120, duration: 450, easing: cubicOut }}>
						<Card card={c} size="sm" aura />
					</div>
				{:else}
					<p class="muted">Rien en échange : c'était un don de ta part.</p>
				{/each}
			</div>
			<div class="celebrate-actions">
				<a class="btn" href="/collection">Voir ma collection</a>
				<button class="btn ghost" onclick={() => (celebration = null)}>Continuer</button>
			</div>
		</div>
	</div>
{/if}

<style>
	.page {
		display: grid;
		gap: 18px;
	}
	.head {
		display: flex;
		align-items: flex-end;
		justify-content: space-between;
		flex-wrap: wrap;
		gap: 14px;
	}
	.head h1 {
		margin: 0;
	}
	.kicker {
		margin: 0 0 4px;
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.12em;
		color: var(--teal);
	}
	.tabs {
		display: flex;
		gap: 4px;
		padding: 4px;
		border-radius: var(--r-pill);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.tabs button {
		display: flex;
		align-items: center;
		gap: 6px;
		padding: 7px 14px;
		border: 0;
		border-radius: var(--r-pill);
		background: none;
		color: var(--fg2);
		font: inherit;
		font-weight: 700;
		cursor: pointer;
	}
	.tabs button.on {
		background: var(--raise);
		color: var(--fg);
	}
	.badge {
		padding: 0 7px;
		border-radius: var(--r-pill);
		background: var(--acc);
		color: #fff;
		font-size: 0.7rem;
	}
	.dim {
		font-size: 0.7rem;
		color: var(--mut);
	}

	.finder {
		display: grid;
		gap: 8px;
		max-width: 560px;
	}
	.field {
		padding: 10px 14px;
		border-radius: var(--r-md);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--fg);
		font: inherit;
	}
	.field:focus {
		outline: none;
		border-color: var(--acc);
	}
	.finder-title {
		margin: 0;
		font-size: 0.7rem;
		text-transform: uppercase;
		letter-spacing: 0.1em;
		color: var(--mut);
	}
	.friends {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
	}
	.friend {
		display: flex;
		align-items: center;
		gap: 8px;
		padding: 5px 12px 5px 5px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--fg);
		font: inherit;
		font-weight: 700;
		cursor: pointer;
	}
	.friend:hover {
		border-color: var(--acc);
	}
	.friend img,
	.friend .avatar-fallback {
		width: 26px;
		height: 26px;
	}
	.partner img,
	.avatar-fallback {
		width: 28px;
		height: 28px;
		border-radius: 50%;
		flex: none;
	}
	.avatar-fallback {
		display: grid;
		place-items: center;
		background: var(--raise);
		font-weight: 800;
		text-transform: uppercase;
	}

	.msg {
		margin: 0;
		padding: 10px 14px;
		border-radius: var(--r-md);
		background: var(--panel);
		border: 1px solid var(--line2);
		font-size: 0.88rem;
	}
	.msg.error {
		color: #ff8fa3;
	}
	.msg.ok {
		display: flex;
		justify-content: space-between;
		color: #9fe0b4;
	}
	.muted {
		margin: 0;
		color: var(--fg2);
	}
	.small {
		font-size: 0.78rem;
	}
	.empty {
		padding: 30px 0;
	}
	.link {
		background: none;
		border: 0;
		padding: 0;
		color: var(--fg2);
		font: inherit;
		font-size: 0.85rem;
		text-decoration: underline;
		cursor: pointer;
	}

	.list {
		display: grid;
		gap: 14px;
	}
	.trade {
		display: grid;
		gap: 14px;
		padding: 16px;
		border-radius: var(--r-lg);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.trade.stale {
		opacity: 0.75;
	}
	.trade-head {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 10px;
	}
	.partner {
		display: flex;
		align-items: center;
		gap: 10px;
		text-decoration: none;
	}
	.partner span {
		display: grid;
	}
	.partner small {
		font-size: 0.7rem;
		color: var(--mut);
	}
	.status {
		padding: 3px 10px;
		border-radius: var(--r-pill);
		font-size: 0.66rem;
		text-transform: uppercase;
		background: var(--raise);
		color: var(--fg2);
	}
	.s-accepted {
		background: rgb(63 191 127 / 15%);
		color: #9fe0b4;
	}
	.s-invalid,
	.s-declined {
		background: rgb(255 61 106 / 12%);
		color: #ff8fa3;
	}
	.sides {
		display: grid;
		grid-template-columns: 1fr auto 1fr;
		align-items: center;
		gap: 14px;
	}
	.side-label {
		margin: 0 0 8px;
		font-size: 0.68rem;
		text-transform: uppercase;
		letter-spacing: 0.08em;
		color: var(--mut);
	}
	.cards {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
	}
	.arrow {
		font-size: 1.4rem;
		color: var(--fg2);
	}
	.actions {
		display: flex;
		align-items: center;
		justify-content: flex-end;
		gap: 10px;
		flex-wrap: wrap;
	}

	.overlay {
		position: fixed;
		inset: 0;
		z-index: 40;
		display: grid;
		place-items: center;
		padding: 16px;
		background: rgb(8 7 11 / 85%);
		backdrop-filter: blur(6px);
	}
	.celebrate {
		display: grid;
		justify-items: center;
		gap: 16px;
		text-align: center;
	}
	.celebrate h2 {
		margin: 0;
	}
	.received {
		display: flex;
		flex-wrap: wrap;
		justify-content: center;
		gap: 16px;
	}
	.celebrate-actions {
		display: flex;
		gap: 10px;
	}
	.celebrate-actions a {
		text-decoration: none;
	}

	@media (max-width: 640px) {
		.sides {
			grid-template-columns: 1fr;
		}
		.arrow {
			transform: rotate(90deg);
			justify-self: center;
		}
	}
</style>

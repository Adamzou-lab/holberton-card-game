<script>
	import { fade, scale } from 'svelte/transition';
	import Card from '#lib/components/Card.svelte';
	import { countByCard } from '#lib/format.js';
	import { game, rarityOf, withImageUrls } from '#lib/game.svelte.js';
	import { supabase } from '#lib/supabase.js';
	import { loadOwners } from '#lib/trades.js';
	import { relationWith } from '#lib/friend-logic.js';
	import { loadFriendships, sendFriendRequest } from '#lib/friends.js';

	/** @type {any[]} */
	let catalog = $state([]);
	/** @type {Map<string, number>} */
	let counts = $state(new Map());
	let loading = $state(true);
	let error = $state('');
	let filter = $state('all');
	/** @type {any} */
	let selected = $state(null);

	async function load(/** @type {string} */ uid) {
		const [cardsRes, mineRes] = await Promise.all([
			supabase
				.from('cards')
				.select(
					'id, name, subtitle, description, rarity_id, image_path, is_active, stat_1, stat_2'
				),
			supabase.from('user_cards').select('card_id').eq('owner_id', uid)
		]);
		if (cardsRes.error || mineRes.error) {
			error = 'Impossible de charger la collection.';
			loading = false;
			return;
		}
		const mine = countByCard(mineRes.data);
		// Une carte retirée du jeu reste visible pour ceux qui la possèdent.
		const visible = cardsRes.data.filter((c) => c.is_active || mine.has(c.id));
		const rank = new Map(game.rarities.map((r, i) => [r.id, i]));
		visible.sort(
			(a, b) =>
				(rank.get(a.rarity_id) ?? 0) - (rank.get(b.rarity_id) ?? 0) ||
				a.name.localeCompare(b.name, 'fr')
		);
		counts = mine;
		catalog = await withImageUrls(visible);
		loading = false;
	}

	$effect(() => {
		if (game.session) load(game.session.user.id);
	});

	const owned = $derived(catalog.filter((c) => counts.has(c.id)).length);
	const shown = $derived(
		filter === 'all'
			? catalog
			: filter === 'owned'
				? catalog.filter((c) => counts.has(c.id))
				: filter === 'missing'
					? catalog.filter((c) => !counts.has(c.id))
					: catalog.filter((c) => c.rarity_id === filter)
	);

	/** Joueurs qui possèdent une carte manquante, pour leur proposer un échange. */
	let whoHas = $state(/** @type {{ card: any, owners: any[] | null } | null} */ (null));
	let friendships = $state(/** @type {import('#lib/friend-logic.js').Friendship[]} */ ([]));
	let requested = $state(/** @type {Set<string>} */ (new Set()));

	/** @param {any} card */
	async function showOwners(card) {
		whoHas = { card, owners: null };
		try {
			const [owners, rows] = await Promise.all([
				loadOwners(card.id, game.session?.user.id ?? ''),
				loadFriendships()
			]);
			friendships = rows;
			whoHas = { card, owners };
		} catch {
			whoHas = { card, owners: [] };
		}
	}

	/** @param {string} playerId */
	const relationOf = (playerId) => relationWith(friendships, game.session?.user.id ?? '', playerId);

	/** @param {{ id: string, nickname: string }} owner */
	async function addFriend(owner) {
		try {
			await sendFriendRequest(owner.nickname);
			requested = new Set([...requested, owner.id]);
			friendships = await loadFriendships();
		} catch {
			requested = new Set([...requested, owner.id]);
		}
	}

	function onKey(/** @type {KeyboardEvent} */ e) {
		if (e.key === 'Escape') {
			selected = null;
			whoHas = null;
		}
	}
</script>

<svelte:head>
	<title>Collection | Holberton's Card Game</title>
</svelte:head>

<svelte:window onkeydown={onKey} />

<section class="head">
	<h1>Ma collection</h1>
	{#if !loading}
		<p>
			<strong>{owned}</strong> cartes sur {catalog.length}
			<span class="bar" style:--p={catalog.length ? owned / catalog.length : 0}></span>
		</p>
	{/if}
	<div class="filters" role="group" aria-label="Filtrer la collection">
		<button class:on={filter === 'all'} onclick={() => (filter = 'all')}>Toutes</button>
		<button class:on={filter === 'owned'} onclick={() => (filter = 'owned')}>Obtenues</button>
		<button class:on={filter === 'missing'} onclick={() => (filter = 'missing')}>Manquantes</button>
		{#each game.rarities as r (r.id)}
			<button class:on={filter === r.id} style:--rc={r.color} onclick={() => (filter = r.id)}>
				<i class="dot"></i>{r.name}
			</button>
		{/each}
	</div>
</section>

{#if loading}
	<p class="muted">Chargement...</p>
{:else if error}
	<p class="error" role="alert">{error}</p>
{:else if shown.length === 0}
	<p class="muted">Aucune carte ici pour le moment.</p>
{:else}
	<div class="grid">
		{#each shown as card (card.id)}
			<div class="cell">
				{#if counts.has(card.id)}
					<Card {card} size="sm" onclick={() => (selected = card)} />
					{#if (counts.get(card.id) ?? 0) > 1}
						<span class="count">x{counts.get(card.id)}</span>
					{/if}
				{:else}
					<div class="missing" style:--rc={rarityOf(card.rarity_id)?.color}>
						<span>?</span>
						<small>{rarityOf(card.rarity_id)?.name}</small>
					</div>
					<button class="who-btn mono" onclick={() => showOwners(card)}>Qui l'a ?</button>
				{/if}
			</div>
		{/each}
	</div>
{/if}

{#if whoHas}
	<div
		class="overlay"
		transition:fade={{ duration: 150 }}
		onclick={(e) => e.target === e.currentTarget && (whoHas = null)}
		role="presentation"
	>
		<div
			class="owners"
			role="dialog"
			aria-modal="true"
			aria-label="Qui possède cette carte"
			in:scale={{ duration: 200, start: 0.92 }}
		>
			<p class="mono owners-kicker" style:color={rarityOf(whoHas.card.rarity_id)?.color}>
				Carte {rarityOf(whoHas.card.rarity_id)?.name ?? ''} manquante
			</p>
			<h2>Qui la possède ?</h2>
			{#if whoHas.owners === null}
				<p class="muted">Recherche...</p>
			{:else if !whoHas.owners.length}
				<p class="muted">Personne ne l'a encore. Elle peut sortir dans un booster.</p>
			{:else}
				<ul>
					{#each whoHas.owners as o (o.id)}
						{@const rel = relationOf(o.id)}
						<li>
							<div class="owner-row">
								<a
									class="owner-link"
									href="/joueur/{o.id}{rel === 'friend' ? `?carte=${whoHas.card.id}` : ''}"
								>
									{#if o.avatar_url}<img src={o.avatar_url} alt="" />{:else}<span
											class="avatar-fallback">{o.username.charAt(0)}</span
										>{/if}
									<span class="owner-name">{o.username}</span>
									<span class="mono owner-copies"
										>{o.copies > 1 ? `x${o.copies} doublon` : 'x1'}</span
									>
								</a>
								{#if rel === 'friend'}
									<a class="mono go" href="/joueur/{o.id}?carte={whoHas.card.id}">proposer</a>
								{:else if rel === 'outgoing' || requested.has(o.id)}
									<span class="mono pending-req">demande envoyée</span>
								{:else if rel === 'incoming'}
									<a class="mono go" href="/amis">répondre</a>
								{:else}
									<button class="mono go add" onclick={() => addFriend(o)}>ajouter en ami</button>
								{/if}
							</div>
						</li>
					{/each}
				</ul>
			{/if}
			<button class="btn ghost" onclick={() => (whoHas = null)}>Fermer</button>
		</div>
	</div>
{/if}

{#if selected}
	<div
		class="overlay"
		transition:fade={{ duration: 150 }}
		onclick={(e) => e.target === e.currentTarget && (selected = null)}
		role="presentation"
	>
		<div
			class="detail"
			role="dialog"
			aria-modal="true"
			aria-label={selected.name}
			in:scale={{ duration: 250, start: 0.85 }}
		>
			<Card card={selected} size="lg" />
			<div class="text">
				<h2>{selected.name}</h2>
				{#if selected.subtitle}<p class="muted">{selected.subtitle}</p>{/if}
				{#if selected.description}<p>{selected.description}</p>{/if}
				<p class="muted">Exemplaires possédés : {counts.get(selected.id) ?? 0}</p>
				<button class="btn ghost" onclick={() => (selected = null)}>Fermer</button>
			</div>
		</div>
	</div>
{/if}

<style>
	.head {
		display: grid;
		gap: 12px;
		margin-bottom: 28px;
	}
	h1 {
		margin: 0;
	}
	.head p {
		margin: 0;
		display: flex;
		align-items: center;
		gap: 12px;
		color: var(--muted);
	}
	.head strong {
		color: var(--fg);
	}
	.bar {
		width: 160px;
		height: 8px;
		border-radius: 999px;
		background: linear-gradient(
			90deg,
			var(--acc2),
			var(--acc) calc(var(--p) * 100%),
			var(--panel) 0
		);
		border: 1px solid var(--line);
	}
	.filters {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
	}
	.filters button {
		--rc: var(--fg);
		padding: 6px 12px;
		border-radius: 999px;
		border: 1px solid var(--line);
		background: none;
		color: var(--muted);
		font: inherit;
		font-size: 0.85rem;
		cursor: pointer;
	}
	.filters button.on {
		color: var(--fg);
		background: color-mix(in srgb, var(--rc) 18%, var(--panel));
		border-color: color-mix(in srgb, var(--rc) 60%, transparent);
	}
	.dot {
		display: inline-block;
		width: 8px;
		height: 8px;
		margin-right: 6px;
		border-radius: 50%;
		background: var(--rc);
		box-shadow: 0 0 8px var(--rc);
	}

	.grid {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
		gap: 22px;
		justify-items: center;
	}
	.cell {
		position: relative;
	}
	.count {
		font-family: var(--pixel);
		position: absolute;
		top: -8px;
		right: -8px;
		padding: 2px 8px;
		border-radius: 999px;
		background: var(--accent);
		font-size: 0.55rem;
	}
	.who-btn {
		display: block;
		margin: 8px auto 0;
		padding: 4px 10px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--fg2);
		font-size: 0.68rem;
		text-transform: uppercase;
		cursor: pointer;
	}
	.who-btn:hover {
		color: var(--fg);
		border-color: var(--dim);
	}
	.owners {
		display: grid;
		gap: 12px;
		width: min(420px, 100%);
		padding: 22px;
		border-radius: var(--r-xl);
		background: var(--bg2);
		border: 1px solid var(--line2);
	}
	.owners h2 {
		margin: 0;
	}
	.owners-kicker {
		margin: 0;
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.1em;
	}
	.owners ul {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
		gap: 4px;
	}
	.owner-row {
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 8px 10px;
		border-radius: var(--r-md);
		background: var(--panel);
	}
	.owner-link {
		flex: 1;
		display: flex;
		align-items: center;
		gap: 10px;
		text-decoration: none;
	}
	.owner-row:hover {
		background: var(--raise);
	}
	.add {
		background: none;
		border: 0;
		padding: 0;
		cursor: pointer;
	}
	.pending-req {
		font-size: 0.66rem;
		text-transform: uppercase;
		color: var(--mut);
	}
	.owners img,
	.avatar-fallback {
		width: 30px;
		height: 30px;
		border-radius: 50%;
	}
	.avatar-fallback {
		display: grid;
		place-items: center;
		background: var(--raise);
		font-weight: 800;
		text-transform: uppercase;
	}
	.owner-name {
		flex: 1;
		font-weight: 700;
	}
	.owner-copies {
		font-size: 0.7rem;
		color: var(--gold);
	}
	.go {
		font-size: 0.68rem;
		text-transform: uppercase;
		color: var(--acc2);
		text-decoration: none;
	}
	.missing {
		width: 150px;
		aspect-ratio: 63 / 88;
		border-radius: 4.5% / 3.2%;
		display: grid;
		place-content: center;
		justify-items: center;
		gap: 6px;
		border: 2px dashed color-mix(in srgb, var(--rc) 50%, transparent);
		background: rgb(255 255 255 / 3%);
		color: rgb(255 255 255 / 25%);
	}
	.missing span {
		font-size: 2.6rem;
		font-weight: 900;
	}
	.missing small {
		color: color-mix(in srgb, var(--rc) 60%, transparent);
		text-transform: uppercase;
		letter-spacing: 0.06em;
		font-size: 0.7rem;
	}

	.overlay {
		position: fixed;
		inset: 0;
		z-index: 40;
		display: grid;
		place-items: center;
		padding: 16px;
		background: rgb(8 7 11 / 80%);
		backdrop-filter: blur(6px);
	}
	.detail {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: center;
		gap: 32px;
		max-width: 760px;
	}
	.text {
		display: grid;
		gap: 10px;
		max-width: 320px;
	}
	.text h2,
	.text p {
		margin: 0;
	}
	.muted {
		color: var(--muted);
	}
	.error {
		color: #ff8fa3;
	}
</style>

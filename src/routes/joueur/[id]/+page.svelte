<script>
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import Card from '#lib/components/Card.svelte';
	import TradeComposer from '#lib/components/TradeComposer.svelte';
	import { game, refreshPendingTrades, withImageUrls } from '#lib/game.svelte.js';
	import { relationWith } from '#lib/friend-logic.js';
	import { loadFriendships, respondFriendRequest, sendFriendRequest } from '#lib/friends.js';
	import { groupCopies } from '#lib/trade-logic.js';
	import { loadCopiesOf, loadProfile } from '#lib/trades.js';

	const id = $derived(page.params.id ?? '');
	const uid = $derived(game.session?.user.id ?? '');

	let profile = $state(
		/** @type {{ id: string, username: string, nickname: string, avatar_url: string | null } | null} */ (
			null
		)
	);
	let groups = $state(/** @type {any[]} */ ([]));
	let loading = $state(true);
	let error = $state('');
	let composing = $state(false);
	let wantCardId = $state(/** @type {string | null} */ (null));
	let sentNotice = $state('');
	let noticeError = $state(false);
	let friendships = $state(/** @type {import('#lib/friend-logic.js').Friendship[]} */ ([]));
	let busy = $state(false);

	const relation = $derived(relationWith(friendships, uid, id));
	const incomingRequest = $derived(
		friendships.find(
			(f) => f.status === 'pending' && f.requester_id === id && f.addressee_id === uid
		)
	);

	async function load(/** @type {string} */ playerId) {
		loading = true;
		error = '';
		// Adresse mal formée : pas la peine d'interroger la base, le joueur n'existe pas.
		if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(playerId)) {
			profile = null;
			loading = false;
			return;
		}
		try {
			const [p, copies, rows] = await Promise.all([
				loadProfile(playerId),
				loadCopiesOf(playerId),
				loadFriendships()
			]);
			profile = p;
			friendships = rows;
			const g = groupCopies(
				copies,
				game.rarities.map((r) => r.id)
			);
			const signed = await withImageUrls(g.map((x) => x.card));
			const urlOf = new Map(signed.map((c) => [c.id, c.image_url]));
			groups = g.map((x) => ({ ...x, card: { ...x.card, image_url: urlOf.get(x.card.id) } }));
			// Arrivée depuis « Qui l'a ? » : on ouvre directement l'offre avec la carte voulue.
			const wanted = page.url.searchParams.get('carte');
			if (wanted && groups.some((x) => x.card.id === wanted)) open(wanted);
		} catch {
			error = 'Impossible de charger ce joueur. Réessaie dans un instant.';
		} finally {
			loading = false;
		}
	}

	$effect(() => {
		if (!id || !uid) return;
		if (id === uid) {
			goto('/collection', { replaceState: true });
			return;
		}
		load(id);
	});

	/** @param {string | null} cardId */
	function open(cardId) {
		if (relation !== 'friend') {
			noticeError = true;
			sentNotice =
				relation === 'outgoing'
					? `Les échanges se font entre amis : ${profile?.username} n'a pas encore accepté ta demande.`
					: relation === 'incoming'
						? `Les échanges se font entre amis : accepte d'abord la demande de ${profile?.username}.`
						: `Les échanges se font entre amis : ajoute ${profile?.username} en ami d'abord.`;
			return;
		}
		wantCardId = cardId;
		composing = true;
	}

	async function addFriend() {
		if (!profile) return;
		busy = true;
		try {
			const result = await sendFriendRequest(profile.nickname);
			noticeError = false;
			sentNotice =
				result === 'accepted'
					? `Vous êtes maintenant amis avec ${profile.username} : vous pouvez échanger.`
					: `Demande d'ami envoyée à ${profile.username}.`;
			friendships = await loadFriendships();
		} catch (e) {
			sentNotice = /** @type {Error} */ (e).message;
			noticeError = true;
		} finally {
			busy = false;
		}
	}

	async function acceptRequest() {
		if (!incomingRequest) return;
		busy = true;
		try {
			await respondFriendRequest(incomingRequest.id, true);
			noticeError = false;
			sentNotice = `Vous êtes maintenant amis avec ${profile?.username}.`;
		} catch (e) {
			sentNotice = /** @type {Error} */ (e).message;
			noticeError = true;
		}
		// Demande acceptée ou déjà annulée : on recharge la relation et la pastille dans tous les cas.
		try {
			friendships = await loadFriendships();
		} catch {
			// La relation sera rechargée à la prochaine visite.
		}
		refreshPendingTrades();
		busy = false;
	}

	/** @param {boolean} gift */
	function sent(gift) {
		composing = false;
		sentNotice = gift
			? `Cadeau envoyé : ${profile?.username} doit l'accepter.`
			: `Offre envoyée à ${profile?.username}. Suis-la dans Échanges.`;
	}

	const totalCopies = $derived(groups.reduce((n, g) => n + g.copies.length, 0));
</script>

<svelte:head>
	<title>{profile ? `${profile.username} | ` : ''}Holberton's Card Game</title>
</svelte:head>

{#if loading}
	<p class="muted">Chargement...</p>
{:else if error}
	<p class="msg error" role="alert">{error}</p>
{:else if !profile}
	<section class="missing">
		<h1>Joueur introuvable</h1>
		<a class="btn" href="/amis">Revenir à mes amis</a>
	</section>
{:else}
	<section class="page">
		<header class="head">
			<div class="who">
				{#if profile.avatar_url}
					<img src={profile.avatar_url} alt="" />
				{:else}
					<span class="avatar-fallback">{profile.username.charAt(0)}</span>
				{/if}
				<div>
					<p class="kicker mono">Collection de</p>
					<h1>{profile.username}</h1>
					<p class="mono nick">@{profile.nickname}{relation === 'friend' ? ' · ami' : ''}</p>
					<p class="mono stats">{groups.length} cartes différentes · {totalCopies} exemplaires</p>
				</div>
			</div>
			{#if relation === 'friend'}
				<button class="btn" onclick={() => open(null)}>Proposer un échange ou offrir</button>
			{:else if relation === 'incoming'}
				<button class="btn" disabled={busy} onclick={acceptRequest}
					>Accepter sa demande d'ami</button
				>
			{:else if relation === 'outgoing'}
				<button class="btn ghost" disabled>Demande d'ami envoyée</button>
			{:else}
				<button class="btn" disabled={busy} onclick={addFriend}>Ajouter en ami</button>
			{/if}
		</header>

		{#if sentNotice}
			<p class="msg" class:ok={!noticeError} class:error={noticeError} role="status">
				{sentNotice}
			</p>
		{/if}

		{#if !groups.length}
			<p class="muted">{profile.username} n'a pas encore de carte.</p>
		{:else}
			<p class="muted small">
				{relation === 'friend'
					? "Clique sur une carte pour proposer de l'échanger."
					: 'Les échanges se font entre amis.'}
			</p>
			<div class="grid">
				{#each groups as g (g.card.id)}
					<button class="tile" onclick={() => open(g.card.id)}>
						<Card card={g.card} size="sm" interactive={false} />
						{#if g.copies.length > 1}<span class="copies mono">x{g.copies.length}</span>{/if}
					</button>
				{/each}
			</div>
		{/if}
	</section>

	{#if composing}
		<TradeComposer
			partner={profile}
			{wantCardId}
			onclose={() => (composing = false)}
			onsent={sent}
		/>
	{/if}
{/if}

<style>
	.page {
		display: grid;
		gap: 18px;
	}
	.head {
		display: flex;
		align-items: center;
		justify-content: space-between;
		flex-wrap: wrap;
		gap: 16px;
	}
	.who {
		display: flex;
		align-items: center;
		gap: 16px;
	}
	.who img,
	.avatar-fallback {
		width: 64px;
		height: 64px;
		border-radius: 50%;
		box-shadow: 0 0 0 3px var(--line2);
	}
	.avatar-fallback {
		display: grid;
		place-items: center;
		background: var(--raise);
		font-size: 1.6rem;
		font-weight: 800;
		text-transform: uppercase;
	}
	.who h1 {
		margin: 0;
	}
	.kicker {
		margin: 0;
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.12em;
		color: var(--teal);
	}
	.nick {
		margin: 2px 0 0;
		font-size: 0.8rem;
		color: var(--fg2);
	}
	.stats {
		margin: 4px 0 0;
		font-size: 0.75rem;
		color: var(--mut);
	}
	.grid {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(160px, 1fr));
		gap: 18px;
		justify-items: center;
	}
	.tile {
		position: relative;
		padding: 6px;
		border: 0;
		border-radius: var(--r-lg);
		background: none;
		cursor: pointer;
		transition: transform 0.15s;
	}
	.tile:hover {
		transform: translateY(-3px);
	}
	.copies {
		position: absolute;
		top: -2px;
		right: -2px;
		padding: 2px 8px;
		border-radius: var(--r-pill);
		background: var(--acc);
		color: #fff;
		font-size: 0.7rem;
		font-weight: 700;
	}
	.muted {
		margin: 0;
		color: var(--fg2);
	}
	.small {
		font-size: 0.8rem;
	}
	.msg {
		margin: 0;
		padding: 10px 14px;
		border-radius: var(--r-md);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.msg.ok {
		color: #9fe0b4;
	}
	.msg.error {
		color: #ff8fa3;
	}
	.missing {
		display: grid;
		justify-items: center;
		gap: 14px;
		padding-top: 10vh;
	}
</style>

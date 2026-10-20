<script>
	import { fade, scale } from 'svelte/transition';
	import { deName } from '#lib/format.js';
	import { game, rarityOf } from '#lib/game.svelte.js';
	import { loadOwners } from '#lib/trades.js';
	import { relationWith } from '#lib/friend-logic.js';
	import { loadFriendships, sendFriendRequest } from '#lib/friends.js';

	/** Joueurs qui possèdent une carte, pour leur proposer un échange ou les ajouter en ami. */
	/**
	 * mystery : personnage jamais rencontré par le joueur, son nom reste caché.
	 * @type {{ card: { id: string, name: string, rarity_id: string }, mystery?: boolean, onclose: () => void }}
	 */
	let { card, mystery = false, onclose } = $props();

	let owners = $state(/** @type {any[] | null} */ (null));
	let friendships = $state(/** @type {import('#lib/friend-logic.js').Friendship[]} */ ([]));
	let requested = $state(/** @type {Set<string>} */ (new Set()));
	let loadFailed = $state(false);
	let friendError = $state('');

	$effect(() => {
		const id = card.id;
		owners = null;
		loadFailed = false;
		Promise.all([loadOwners(id, game.session?.user.id ?? ''), loadFriendships()])
			.then(([list, rows]) => {
				friendships = rows;
				owners = list;
			})
			.catch(() => {
				loadFailed = true;
				owners = [];
			});
	});

	/** @param {string} playerId */
	const relationOf = (playerId) => relationWith(friendships, game.session?.user.id ?? '', playerId);

	/** @param {{ id: string, nickname: string }} owner */
	async function addFriend(owner) {
		friendError = '';
		try {
			await sendFriendRequest(owner.nickname);
			requested = new Set([...requested, owner.id]);
			friendships = await loadFriendships();
		} catch (e) {
			friendError = /** @type {Error} */ (e).message;
		}
	}
</script>

<svelte:window onkeydown={(e) => e.key === 'Escape' && onclose()} />

<div
	class="overlay"
	transition:fade={{ duration: 150 }}
	onclick={(e) => e.target === e.currentTarget && onclose()}
	role="presentation"
>
	<div
		class="owners"
		role="dialog"
		aria-modal="true"
		aria-label="Qui possède cette carte"
		in:scale={{ duration: 200, start: 0.92 }}
	>
		<p class="mono owners-kicker" style:color={rarityOf(card.rarity_id)?.color}>
			Carte {rarityOf(card.rarity_id)?.name ?? ''}
			{mystery ? "d'un personnage mystère" : deName(card.name)} manquante
		</p>
		<h2>Qui la possède ?</h2>
		{#if owners === null}
			<p class="muted">Recherche...</p>
		{:else if loadFailed}
			<p class="error" role="alert">Impossible de charger la liste. Réessaie dans un instant.</p>
		{:else if !owners.length}
			<p class="muted">Personne ne l'a encore. Elle peut sortir dans un booster.</p>
		{:else}
			<ul>
				{#each owners as o (o.id)}
					{@const rel = relationOf(o.id)}
					<li>
						<div class="owner-row">
							<a
								class="owner-link"
								href="/joueur/{o.id}{rel === 'friend' ? `?carte=${card.id}` : ''}"
							>
								{#if o.avatar_url}<img src={o.avatar_url} alt="" />{:else}<span
										class="avatar-fallback">{o.username.charAt(0)}</span
									>{/if}
								<span class="owner-name">{o.username}</span>
								<span class="mono owner-copies">{o.copies > 1 ? `x${o.copies} doublon` : 'x1'}</span
								>
							</a>
							{#if rel === 'friend'}
								<a class="mono go" href="/joueur/{o.id}?carte={card.id}">proposer</a>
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
		{#if friendError}<p class="error" role="alert">{friendError}</p>{/if}
		<button class="btn ghost" onclick={() => onclose()}>Fermer</button>
	</div>
</div>

<style>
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
	.error {
		margin: 0;
		color: #ff8fa3;
	}
	.muted {
		color: var(--muted);
	}
</style>

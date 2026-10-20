<script>
	import { untrack } from 'svelte';
	import { fly } from 'svelte/transition';
	import TradeComposer from '#lib/components/TradeComposer.svelte';
	import { isValidNickname, normalizeNickname, splitFriendships } from '#lib/friend-logic.js';
	import {
		cancelFriendRequest,
		loadFriendships,
		removeFriend,
		respondFriendRequest,
		sendFriendRequest,
		setNickname
	} from '#lib/friends.js';
	import { game, refreshPendingTrades, refreshProfile } from '#lib/game.svelte.js';

	/** @typedef {import('#lib/friend-logic.js').PlayerRef} PlayerRef */

	const uid = $derived(game.session?.user.id ?? '');
	let rows = $state(/** @type {import('#lib/friend-logic.js').Friendship[]} */ ([]));
	let loading = $state(true);
	let error = $state('');
	let loadFailed = $state(false);
	let notice = $state('');
	let busy = $state(/** @type {string | null} */ (null));

	let addInput = $state('');
	let editing = $state(false);
	let nickInput = $state('');
	let copied = $state(false);
	let confirmRemove = $state(/** @type {string | null} */ (null));
	let composeWith = $state(/** @type {PlayerRef | null} */ (null));

	const split = $derived(splitFriendships(rows, uid));

	async function load() {
		error = '';
		loadFailed = false;
		try {
			rows = await loadFriendships();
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

	// Une nouvelle demande d'ami arrive (pastille mise à jour chaque minute) : on recharge la liste.
	let seenPending = -1;
	$effect(() => {
		const n = game.pendingFriends;
		if (seenPending >= 0 && n !== seenPending) untrack(load);
		seenPending = n;
	});

	/** @param {string} key @param {() => Promise<unknown>} action */
	async function run(key, action) {
		busy = key;
		error = '';
		notice = '';
		let failure = '';
		try {
			await action();
		} catch (e) {
			failure = /** @type {Error} */ (e).message;
		}
		// Même en cas d'échec (demande déjà annulée par exemple), on recharge pour coller au serveur.
		await load();
		if (failure) error = failure;
		busy = null;
	}

	function add(/** @type {SubmitEvent} */ e) {
		e.preventDefault();
		const nick = normalizeNickname(addInput);
		if (!isValidNickname(nick)) {
			error = 'Pseudo invalide : 3 à 20 caractères, lettres, chiffres, « _ » ou « . ».';
			return;
		}
		run('add', async () => {
			const result = await sendFriendRequest(nick);
			notice =
				result === 'accepted'
					? `Vous êtes maintenant amis avec @${nick} !`
					: `Demande envoyée à @${nick}.`;
			addInput = '';
		});
	}

	function saveNickname(/** @type {SubmitEvent} */ e) {
		e.preventDefault();
		if (!isValidNickname(nickInput)) {
			error = 'Pseudo invalide : 3 à 20 caractères, lettres minuscules, chiffres, « _ » ou « . ».';
			return;
		}
		run('nick', async () => {
			const saved = await setNickname(nickInput);
			await refreshProfile();
			editing = false;
			notice = `Ton pseudo est maintenant @${saved}.`;
		});
	}

	async function copyNickname() {
		try {
			await navigator.clipboard.writeText(`@${game.profile?.nickname}`);
			copied = true;
			setTimeout(() => (copied = false), 1500);
		} catch {
			// presse-papiers indisponible : le pseudo reste affiché à l'écran
		}
	}

	/** @param {PlayerRef} player */
	function remove(player) {
		if (confirmRemove !== player.id) {
			confirmRemove = player.id;
			return;
		}
		confirmRemove = null;
		run(`remove-${player.id}`, async () => {
			await removeFriend(player.id);
			notice = `${player.username} a été retiré de tes amis.`;
		});
	}
</script>

<svelte:head>
	<title>Amis | Holberton's Card Game</title>
</svelte:head>

<section class="page">
	<header class="head">
		<div>
			<p class="kicker mono">Entre joueurs</p>
			<h1>Amis</h1>
			<p class="muted">Les échanges et les cadeaux se font entre amis.</p>
		</div>

		<div class="me-card">
			<p class="mono label">Ton pseudo</p>
			{#if editing}
				<form class="inline" onsubmit={saveNickname}>
					<span class="at mono">@</span>
					<input class="field" maxlength="21" bind:value={nickInput} aria-label="Nouveau pseudo" />
					<button class="btn small" disabled={busy === 'nick'}>Enregistrer</button>
					<button class="link" type="button" onclick={() => (editing = false)}>annuler</button>
				</form>
			{:else}
				<div class="inline">
					<strong class="nick mono">@{game.profile?.nickname}</strong>
					<button class="chip mono" onclick={copyNickname}>{copied ? 'copié' : 'copier'}</button>
					<button
						class="chip mono"
						onclick={() => {
							nickInput = game.profile?.nickname ?? '';
							editing = true;
						}}>modifier</button
					>
				</div>
			{/if}
			<p class="muted small">Donne ce pseudo à tes amis pour qu'ils t'ajoutent.</p>
		</div>
	</header>

	<form class="add" onsubmit={add}>
		<span class="at mono">@</span>
		<input
			class="field"
			placeholder="pseudo de ton ami"
			maxlength="21"
			bind:value={addInput}
			aria-label="Pseudo de l'ami à ajouter"
		/>
		<button class="btn" disabled={busy === 'add' || !addInput.trim()}>Ajouter en ami</button>
	</form>

	{#if error}<p class="msg error" role="alert">{error}</p>{/if}
	{#if notice}<p class="msg ok" role="status">{notice}</p>{/if}

	{#if loading}
		<p class="muted">Chargement...</p>
	{:else}
		{#if split.incoming.length}
			<section class="block">
				<h2>Demandes reçues <span class="badge mono">{split.incoming.length}</span></h2>
				<ul>
					{#each split.incoming as r (r.id)}
						<li in:fly={{ y: 8, duration: 180 }}>
							{@render player(r.player)}
							<div class="actions">
								<button
									class="btn ghost small"
									disabled={busy === r.id}
									onclick={() => run(r.id, () => respondFriendRequest(r.id, false))}>Refuser</button
								>
								<button
									class="btn small"
									disabled={busy === r.id}
									onclick={() => run(r.id, () => respondFriendRequest(r.id, true))}>Accepter</button
								>
							</div>
						</li>
					{/each}
				</ul>
			</section>
		{/if}

		<section class="block">
			<h2>Mes amis <span class="mono dim">{split.friends.length}</span></h2>
			{#if loadFailed}
				<p class="muted">Ta liste d'amis n'a pas pu être chargée.</p>
			{:else if !split.friends.length}
				<p class="muted">
					Pas encore d'ami. Ajoute quelqu'un avec son pseudo pour pouvoir échanger.
				</p>
			{:else}
				<ul>
					{#each split.friends as f (f.id)}
						<li>
							{@render player(f.player)}
							<div class="actions">
								<a class="chip-btn" href="/joueur/{f.player.id}">Collection</a>
								<button class="chip-btn" onclick={() => (composeWith = f.player)}
									>Échanger ou offrir</button
								>
								<button
									class="link danger"
									disabled={busy === `remove-${f.player.id}`}
									onclick={() => remove(f.player)}
								>
									{confirmRemove === f.player.id ? 'confirmer le retrait' : 'retirer'}
								</button>
							</div>
						</li>
					{/each}
				</ul>
			{/if}
		</section>

		{#if split.outgoing.length}
			<section class="block">
				<h2>Demandes envoyées <span class="mono dim">{split.outgoing.length}</span></h2>
				<ul>
					{#each split.outgoing as r (r.id)}
						<li>
							{@render player(r.player)}
							<div class="actions">
								<span class="mono dim">en attente</span>
								<button
									class="link"
									disabled={busy === r.id}
									onclick={() => run(r.id, () => cancelFriendRequest(r.id))}>annuler</button
								>
							</div>
						</li>
					{/each}
				</ul>
			</section>
		{/if}
	{/if}
</section>

{#snippet player(/** @type {PlayerRef} */ p)}
	<a class="player" href="/joueur/{p.id}">
		{#if p.avatar_url}<img src={p.avatar_url} alt="" />{:else}<span class="avatar-fallback"
				>{p.username.charAt(0)}</span
			>{/if}
		<span>
			<strong>{p.username}</strong>
			<small class="mono">@{p.nickname}</small>
		</span>
	</a>
{/snippet}

{#if composeWith}
	<TradeComposer
		partner={composeWith}
		onclose={() => (composeWith = null)}
		onsent={(gift) => {
			notice = gift
				? `Cadeau envoyé à ${composeWith?.username} : il doit l'accepter.`
				: `Offre envoyée à ${composeWith?.username}. Suis-la dans Échanges.`;
			composeWith = null;
		}}
	/>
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
		gap: 16px;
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
	.me-card {
		display: grid;
		gap: 6px;
		padding: 14px 16px;
		border-radius: var(--r-lg);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.label {
		margin: 0;
		font-size: 0.68rem;
		text-transform: uppercase;
		letter-spacing: 0.1em;
		color: var(--mut);
	}
	.nick {
		font-size: 1.15rem;
		color: var(--fg);
	}
	.inline {
		display: flex;
		align-items: center;
		gap: 8px;
		flex-wrap: wrap;
	}
	.add {
		display: flex;
		align-items: center;
		gap: 8px;
		max-width: 520px;
		padding: 6px 6px 6px 14px;
		border-radius: var(--r-md);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.add .field {
		flex: 1;
		border: 0;
		background: none;
		padding: 8px 0;
	}
	.at {
		color: var(--mut);
		font-weight: 700;
	}
	.field {
		padding: 8px 12px;
		border-radius: var(--r-md);
		border: 1px solid var(--line2);
		background: var(--panel2);
		color: var(--fg);
		font: inherit;
	}
	.field:focus {
		outline: none;
		border-color: var(--acc);
	}
	.add .field:focus {
		outline: none;
	}
	.block {
		display: grid;
		gap: 10px;
	}
	.block h2 {
		margin: 0;
		font-size: 1.15rem;
		display: flex;
		align-items: center;
		gap: 8px;
	}
	ul {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
		gap: 8px;
	}
	li {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 12px;
		flex-wrap: wrap;
		padding: 10px 14px;
		border-radius: var(--r-lg);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.player {
		display: flex;
		align-items: center;
		gap: 12px;
		text-decoration: none;
	}
	.player span {
		display: grid;
	}
	.player small {
		font-size: 0.72rem;
		color: var(--mut);
	}
	.player img,
	.avatar-fallback {
		width: 36px;
		height: 36px;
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
	.actions {
		display: flex;
		align-items: center;
		gap: 8px;
		flex-wrap: wrap;
	}
	.badge {
		padding: 0 7px;
		border-radius: var(--r-pill);
		background: var(--acc);
		color: #fff;
		font-size: 0.72rem;
	}
	.dim {
		font-size: 0.75rem;
		color: var(--mut);
	}
	.chip,
	.chip-btn {
		padding: 6px 10px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: var(--panel2);
		color: var(--fg2);
		font: inherit;
		font-size: 0.8rem;
		text-decoration: none;
		cursor: pointer;
	}
	.chip {
		font-size: 0.68rem;
		text-transform: uppercase;
	}
	.chip:hover,
	.chip-btn:hover {
		color: var(--fg);
		border-color: var(--dim);
	}
	.btn.small {
		padding: 8px 14px;
		font-size: 0.85rem;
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
	.link.danger {
		color: #ff8fa3;
	}
	.msg {
		margin: 0;
		padding: 10px 14px;
		border-radius: var(--r-md);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.msg.error {
		color: #ff8fa3;
	}
	.msg.ok {
		color: #9fe0b4;
	}
	.muted {
		margin: 0;
		color: var(--fg2);
	}
	.small {
		font-size: 0.78rem;
	}
</style>

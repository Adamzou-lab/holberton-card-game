<script>
	import { fade, scale } from 'svelte/transition';
	import Card from '#lib/components/Card.svelte';
	import { game, withImageUrls } from '#lib/game.svelte.js';
	import { groupCopies, pickCopies } from '#lib/trade-logic.js';
	import { loadCopiesOf, loadEngagedCopies, proposeTrade } from '#lib/trades.js';

	/**
	 * Composer une offre d'échange (ou un cadeau) avec un joueur.
	 * @type {{
	 *   partner: { id: string, username: string, avatar_url: string | null },
	 *   wantCardId?: string | null,
	 *   onclose: () => void,
	 *   onsent: (gift: boolean) => void
	 * }}
	 */
	let { partner, wantCardId = null, onclose, onsent } = $props();

	/** @typedef {import('#lib/trade-logic.js').CardGroup & { card: { image_url?: string | null } }} Group */

	let mine = $state(/** @type {Group[]} */ ([]));
	/** Nombre total d'exemplaires possédés par carte, offres en cours comprises. */
	let owned = $state(/** @type {Map<string, number>} */ (new Map()));
	let theirs = $state(/** @type {Group[]} */ ([]));
	let give = $state(/** @type {Map<string, number>} */ (new Map()));
	let get = $state(/** @type {Map<string, number>} */ (new Map()));
	let onlyDoubles = $state(false);
	let loading = $state(true);
	let sending = $state(false);
	let error = $state('');

	async function load() {
		const uid = /** @type {string} */ (game.session?.user.id);
		const order = game.rarities.map((r) => r.id);
		const [a, b, engaged] = await Promise.all([
			loadCopiesOf(uid),
			loadCopiesOf(partner.id),
			loadEngagedCopies()
		]);
		owned = new Map(groupCopies(a, order).map((g) => [g.card.id, g.copies.length]));
		// Un exemplaire déjà engagé dans une offre en cours ne peut pas partir dans une autre.
		const ga = groupCopies(
			a.filter((c) => !engaged.has(c.id)),
			order
		);
		const gb = groupCopies(
			b.filter((c) => !engaged.has(c.id)),
			order
		);
		const signed = await withImageUrls([...ga, ...gb].map((g) => g.card));
		const urlOf = new Map(signed.map((c) => [c.id, c.image_url]));
		const withUrl = (/** @type {import('#lib/trade-logic.js').CardGroup} */ g) => ({
			...g,
			card: { ...g.card, image_url: urlOf.get(g.card.id) }
		});
		mine = ga.map(withUrl);
		theirs = gb.map(withUrl);
		if (wantCardId && theirs.some((g) => g.card.id === wantCardId))
			get = new Map([[wantCardId, 1]]);
	}

	$effect(() => {
		load()
			.catch((e) => (error = e.message))
			.finally(() => (loading = false));
	});

	/** Un clic ajoute un exemplaire ; après le dernier, on revient à zéro. */
	function bump(/** @type {Map<string, number>} */ map, /** @type {Group} */ group) {
		const n = map.get(group.card.id) ?? 0;
		const next = n >= group.copies.length ? 0 : n + 1;
		const copy = new Map(map);
		if (next) copy.set(group.card.id, next);
		else copy.delete(group.card.id);
		return copy;
	}

	const sum = (/** @type {Map<string, number>} */ m) => [...m.values()].reduce((a, b) => a + b, 0);
	const giveCount = $derived(sum(give));
	const getCount = $derived(sum(get));
	const tooMany = $derived(giveCount + getCount > game.maxTradeItems);
	const gift = $derived(getCount === 0);
	const lastCopies = $derived(
		mine.filter((g) => (give.get(g.card.id) ?? 0) === (owned.get(g.card.id) ?? g.copies.length))
	);
	const shownMine = $derived(onlyDoubles ? mine.filter((g) => g.copies.length > 1) : mine);

	async function send() {
		if (!giveCount || tooMany) return;
		sending = true;
		error = '';
		try {
			await proposeTrade(partner.id, pickCopies(mine, give), pickCopies(theirs, get));
			onsent(gift);
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		} finally {
			sending = false;
		}
	}

	function onKey(/** @type {KeyboardEvent} */ e) {
		if (e.key === 'Escape' && !sending) onclose();
	}
</script>

<svelte:window onkeydown={onKey} />

<div class="overlay" transition:fade={{ duration: 150 }}>
	<div
		class="composer"
		role="dialog"
		aria-modal="true"
		aria-label="Proposer un échange"
		in:scale={{ duration: 200, start: 0.96 }}
	>
		<header class="head">
			<div class="who">
				{#if partner.avatar_url}<img src={partner.avatar_url} alt="" />{/if}
				<div>
					<p class="kicker mono">Échange avec</p>
					<h2>{partner.username}</h2>
				</div>
			</div>
			<button class="link" onclick={onclose} disabled={sending}>fermer</button>
		</header>

		{#if loading}
			<p class="muted">Chargement des collections...</p>
		{:else}
			<div class="cols">
				<section class="col">
					<div class="col-head">
						<h3>Tu donnes <span class="mono">{giveCount}</span></h3>
						<label class="toggle mono"
							><input type="checkbox" bind:checked={onlyDoubles} /> doublons seulement</label
						>
					</div>
					{#if !shownMine.length}
						<p class="muted">
							{onlyDoubles
								? "Tu n'as pas de doublon."
								: "Ta collection est vide : ouvre d'abord des boosters."}
						</p>
					{/if}
					<div class="grid">
						{#each shownMine as g (g.card.id)}
							{@const n = give.get(g.card.id) ?? 0}
							<button class="pick" class:on={n > 0} onclick={() => (give = bump(give, g))}>
								<Card card={g.card} size="xs" interactive={false} />
								{#if g.copies.length > 1}<span class="copies mono">x{g.copies.length}</span>{/if}
								{#if n > 0}<span class="count mono">{n}</span>{/if}
								{#if n > 0 && n === g.copies.length}<span class="last mono">dernier</span>{/if}
							</button>
						{/each}
					</div>
				</section>

				<section class="col">
					<div class="col-head">
						<h3>Tu reçois <span class="mono">{getCount}</span></h3>
						<span class="mono hint">{gift ? 'rien : ce sera un cadeau' : ''}</span>
					</div>
					{#if !theirs.length}
						<p class="muted">
							{partner.username} n'a encore aucune carte. Tu peux lui faire un cadeau.
						</p>
					{/if}
					<div class="grid">
						{#each theirs as g (g.card.id)}
							{@const n = get.get(g.card.id) ?? 0}
							<button class="pick" class:on={n > 0} onclick={() => (get = bump(get, g))}>
								<Card card={g.card} size="xs" interactive={false} />
								{#if g.copies.length > 1}<span class="copies mono">x{g.copies.length}</span>{/if}
								{#if n > 0}<span class="count mono">{n}</span>{/if}
							</button>
						{/each}
					</div>
				</section>
			</div>
		{/if}

		{#if lastCopies.length}
			<p class="warn">
				Tu donnes ton dernier exemplaire de : {lastCopies.map((g) => g.card.name).join(', ')}.
			</p>
		{/if}
		{#if tooMany}<p class="warn">Un échange contient au plus {game.maxTradeItems} cartes.</p>{/if}
		{#if error}<p class="error" role="alert">{error}</p>{/if}

		<footer class="foot">
			<span class="mono summary">
				{giveCount} donnée{giveCount > 1 ? 's' : ''} · {getCount} reçue{getCount > 1 ? 's' : ''}
			</span>
			<button class="btn" onclick={send} disabled={sending || !giveCount || tooMany}>
				{sending ? 'Envoi...' : gift ? 'Envoyer le cadeau' : "Proposer l'échange"}
			</button>
		</footer>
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
		background: rgb(8 7 11 / 82%);
		backdrop-filter: blur(6px);
	}
	.composer {
		width: min(1040px, 100%);
		max-height: calc(100vh - 32px);
		overflow-y: auto;
		display: grid;
		gap: 14px;
		padding: 22px;
		border-radius: var(--r-xl);
		background: var(--bg2);
		border: 1px solid var(--line2);
		box-shadow: 0 30px 80px rgb(0 0 0 / 55%);
	}
	.head,
	.foot,
	.col-head {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 12px;
	}
	.who {
		display: flex;
		align-items: center;
		gap: 12px;
	}
	.who img {
		width: 40px;
		height: 40px;
		border-radius: 50%;
	}
	.who h2 {
		margin: 0;
	}
	.kicker {
		margin: 0;
		font-size: 0.7rem;
		text-transform: uppercase;
		letter-spacing: 0.12em;
		color: var(--teal);
	}
	.cols {
		display: grid;
		grid-template-columns: 1fr 1fr;
		gap: 18px;
	}
	.col {
		display: grid;
		align-content: start;
		gap: 10px;
		padding: 14px;
		border-radius: var(--r-lg);
		background: var(--panel);
		border: 1px solid var(--line2);
		min-height: 200px;
	}
	.col h3 {
		margin: 0;
		font-size: 1rem;
	}
	.col h3 .mono {
		margin-left: 6px;
		padding: 1px 8px;
		border-radius: var(--r-pill);
		background: var(--raise);
		font-size: 0.75rem;
	}
	.toggle,
	.hint {
		display: flex;
		align-items: center;
		gap: 6px;
		font-size: 0.68rem;
		text-transform: uppercase;
		color: var(--mut);
	}
	.toggle input {
		accent-color: var(--acc);
	}
	.grid {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(104px, 1fr));
		gap: 10px;
		justify-items: center;
		max-height: 52vh;
		overflow-y: auto;
		padding: 4px;
	}
	.pick {
		position: relative;
		padding: 4px;
		border: 0;
		border-radius: 10px;
		background: none;
		cursor: pointer;
		opacity: 0.8;
		transition:
			opacity 0.15s,
			transform 0.15s;
	}
	.pick:hover {
		opacity: 1;
	}
	.pick.on {
		opacity: 1;
		transform: translateY(-3px);
		box-shadow:
			0 0 0 2px var(--acc),
			0 8px 20px rgb(225 0 60 / 30%);
	}
	.copies,
	.count,
	.last {
		position: absolute;
		padding: 1px 6px;
		border-radius: var(--r-pill);
		font-size: 0.62rem;
		font-weight: 700;
	}
	.copies {
		top: -4px;
		left: -4px;
		background: var(--raise);
		color: var(--fg2);
		box-shadow: 0 0 0 1px var(--line2);
	}
	.count {
		top: -6px;
		right: -6px;
		background: var(--acc);
		color: #fff;
	}
	.last {
		bottom: -6px;
		left: 50%;
		transform: translateX(-50%);
		background: var(--gold);
		color: #1a1206;
		text-transform: uppercase;
	}
	.summary {
		font-size: 0.8rem;
		color: var(--fg2);
	}
	.warn,
	.error,
	.muted {
		margin: 0;
		font-size: 0.85rem;
	}
	.warn {
		color: var(--gold);
	}
	.error {
		color: #ff8fa3;
	}
	.muted {
		color: var(--fg2);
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
	@media (max-width: 760px) {
		.cols {
			grid-template-columns: 1fr;
		}
	}
</style>

<script>
	import { fade, scale } from 'svelte/transition';
	import Card from '#lib/components/Card.svelte';
	import OwnersDialog from '#lib/components/OwnersDialog.svelte';
	import { groupByCharacter, metFirst } from '#lib/characters.js';
	import { formatCoins } from '#lib/coins.js';
	import { countByCard } from '#lib/format.js';
	import {
		boosterOf,
		categoryOf,
		game,
		rarityOf,
		recycleDuplicates,
		recyclePreview,
		withImageUrls,
		isCardVisible
	} from '#lib/game.svelte.js';
	import { supabase } from '#lib/supabase.js';

	/** @type {any[]} */
	let catalog = $state([]);
	/** @type {{ id: string, name: string, category_id: string, promo: string | null }[]} */
	let characters = $state([]);
	/** @type {Map<string, number>} */
	let counts = $state(new Map());
	let loading = $state(true);
	let error = $state('');
	let filter = $state('all');
	/** @type {any} */
	let selected = $state(null);
	/** Carte manquante dont on cherche les propriétaires. */
	let whoHas = $state(/** @type {any} */ (null));
	let busy = $state(false);
	let recycleMsg = $state(
		/** @type {{ kind: 'ok' | 'error' | 'muted', text: string } | null} */ (null)
	);

	async function load(/** @type {string} */ uid) {
		const [cardsRes, charactersRes, mineRes] = await Promise.all([
			supabase
				.from('cards')
				.select(
					'id, character_id, booster_id, name, title, subtitle, description, rarity_id, image_path, is_active, stat_1, stat_2'
				),
			supabase.from('characters').select('id, name, category_id, promo'),
			supabase.from('user_cards').select('card_id').eq('owner_id', uid)
		]);
		if (cardsRes.error || charactersRes.error || mineRes.error) {
			error = 'Impossible de charger la collection.';
			loading = false;
			return;
		}
		const mine = countByCard(mineRes.data);
		// Une carte retirée du jeu reste visible pour ceux qui la possèdent. Les cartes d'un booster
		// secret restent cachées tant qu'on ne les a pas, même si la base les renvoie.
		const visible = cardsRes.data.filter((c) => isCardVisible(c, mine.has(c.id)));
		counts = mine;
		characters = charactersRes.data;
		catalog = await withImageUrls(visible);
		loading = false;
	}

	$effect(() => {
		if (game.session) load(game.session.user.id);
	});

	const owned = $derived(catalog.filter((c) => counts.has(c.id)).length);
	/** Personnages dont le joueur a au moins une carte : les autres restent des mystères. */
	const met = $derived(new Set(catalog.filter((c) => counts.has(c.id)).map((c) => c.character_id)));
	const groups = $derived(
		metFirst(
			groupByCharacter(characters, catalog, game.rarities, game.categories, game.boosters).filter(
				(g) => g.versions.length
			),
			met
		)
	);
	const metCharacters = $derived(groups.filter((g) => met.has(g.character.id)));
	/** Boosters dont au moins une carte est visible : seuls ceux-là ont un filtre. */
	const shownBoosters = $derived(
		game.boosters.filter((b) => catalog.some((c) => c.booster_id === b.id))
	);
	// Les catégories ne regroupent que des personnages rencontrés, pour ne rien révéler.
	const shownCategories = $derived(
		game.categories.filter((c) => metCharacters.some((g) => g.character.category_id === c.id))
	);

	/** @param {any} card */
	function keep(card) {
		if (filter === 'owned') return counts.has(card.id);
		if (filter === 'missing') return !counts.has(card.id);
		if (filter.startsWith('r:')) return card.rarity_id === filter.slice(2);
		if (filter.startsWith('b:')) return card.booster_id === filter.slice(2);
		return true;
	}

	const shown = $derived(
		groups
			.filter(
				(g) =>
					!filter.startsWith('c:') ||
					(met.has(g.character.id) && g.character.category_id === filter.slice(2))
			)
			.map((g) => ({ ...g, cards: g.versions.filter(keep) }))
			.filter((g) => g.cards.length)
	);

	/**
	 * Recycle les doublons (tous, ou ceux d'une carte) après confirmation, puis recharge la collection.
	 * @param {string | null} [cardId]
	 */
	async function recycle(cardId = null) {
		const uid = game.session?.user.id;
		if (!uid || busy) return;
		busy = true;
		recycleMsg = null;
		let cancelled = false;
		try {
			const preview = await recyclePreview(cardId);
			if (preview.copies === 0) {
				recycleMsg = { kind: 'muted', text: 'Aucun doublon à recycler.' };
			} else if (
				confirm(
					`Recycler ${preview.copies} doublon(s) pour ${formatCoins(preview.coins)} ? Tu gardes un exemplaire de chaque carte.`
				)
			) {
				const done = await recycleDuplicates(cardId);
				await load(uid);
				recycleMsg = {
					kind: 'ok',
					text: `+${formatCoins(done.coins)} : ${done.copies} doublon(s) recyclé(s).`
				};
			} else {
				cancelled = true;
			}
		} catch (e) {
			recycleMsg = {
				kind: 'error',
				text: `Recyclage impossible : ${/** @type {Error} */ (e).message}`
			};
		} finally {
			busy = false;
			// Depuis la fenêtre d'une carte, elle se ferme une fois l'opération faite (annulation exceptée).
			if (cardId && !cancelled) selected = null;
		}
	}

	function onKey(/** @type {KeyboardEvent} */ e) {
		if (e.key === 'Escape' && !whoHas) selected = null;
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
			<span class="mono met">{metCharacters.length} / {groups.length} personnages rencontrés</span>
			<span class="mono coins">{formatCoins(game.profile?.hippo_coins)}</span>
		</p>
	{/if}
	<div class="recycle">
		<button class="btn ghost" onclick={() => recycle()} disabled={busy}>
			Recycler mes doublons
		</button>
		{#if recycleMsg}
			<div class={recycleMsg.kind} role={recycleMsg.kind === 'error' ? 'alert' : 'status'}>
				{recycleMsg.text}
			</div>
		{/if}
	</div>
	<div class="filters" role="group" aria-label="Filtrer la collection">
		<button class:on={filter === 'all'} onclick={() => (filter = 'all')}>Toutes</button>
		<button class:on={filter === 'owned'} onclick={() => (filter = 'owned')}>Obtenues</button>
		<button class:on={filter === 'missing'} onclick={() => (filter = 'missing')}>Manquantes</button>
		{#each game.rarities as r (r.id)}
			<button
				class:on={filter === `r:${r.id}`}
				style:--rc={r.color}
				onclick={() => (filter = `r:${r.id}`)}
			>
				<i class="dot"></i>{r.name}
			</button>
		{/each}
		{#if shownBoosters.length > 1}
			{#each shownBoosters as b (b.id)}
				<button
					class:on={filter === `b:${b.id}`}
					style:--rc={b.color}
					onclick={() => (filter = `b:${b.id}`)}
				>
					<i class="dot"></i>{b.name}
				</button>
			{/each}
		{/if}
		{#if shownCategories.length > 1}
			{#each shownCategories as c (c.id)}
				<button class:on={filter === `c:${c.id}`} onclick={() => (filter = `c:${c.id}`)}>
					{c.name}
				</button>
			{/each}
		{/if}
	</div>
</section>

{#if loading}
	<p class="muted">Chargement...</p>
{:else if error}
	<p class="error" role="alert">{error}</p>
{:else if shown.length === 0}
	<p class="muted">Aucune carte ici pour le moment.</p>
{:else}
	<div class="roster">
		{#each shown as { character, versions, cards } (character.id)}
			{@const have = versions.filter((v) => counts.has(v.id)).length}
			{@const known = met.has(character.id)}
			<section class="person" class:mystery={!known}>
				<svelte:element
					this={known ? 'a' : 'div'}
					class="person-head"
					href={known ? `/personnage/${character.id}` : undefined}
				>
					{#if known}
						<h2>{character.name}</h2>
						<span class="mono cat">{categoryOf(character.category_id)?.name ?? ''}</span>
					{:else}
						<h2>Personnage mystère</h2>
						<span class="mono cat">à découvrir</span>
					{/if}
					<span class="dots" aria-label="{have} cartes obtenues sur {versions.length}">
						{#each versions as v (v.id)}
							<i
								class:got={counts.has(v.id)}
								style:--rc={rarityOf(v.rarity_id)?.color}
								title={rarityOf(v.rarity_id)?.name}
							></i>
						{/each}
					</span>
					<span class="mono progress">{have} / {versions.length}</span>
				</svelte:element>
				<div class="row">
					{#each cards as card (card.id)}
						<div class="cell">
							{#if counts.has(card.id)}
								<Card {card} size="sm" onclick={() => (selected = card)} />
								{#if (counts.get(card.id) ?? 0) > 1}
									<span class="count">x{counts.get(card.id)}</span>
								{/if}
							{:else}
								{@const booster = boosterOf(card.booster_id)}
								<div class="missing" style:--rc={rarityOf(card.rarity_id)?.color}>
									<span>?</span>
									<small>{rarityOf(card.rarity_id)?.name}</small>
									{#if booster}
										<small class="set-name" style:color={booster.color}>{booster.name}</small>
									{/if}
								</div>
								<button class="who-btn mono" onclick={() => (whoHas = card)}>Qui l'a ?</button>
							{/if}
						</div>
					{/each}
				</div>
			</section>
		{/each}
	</div>
{/if}

{#if whoHas}
	<OwnersDialog
		card={whoHas}
		mystery={!met.has(whoHas.character_id)}
		onclose={() => (whoHas = null)}
	/>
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
				<p class="mono kicker" style:color={rarityOf(selected.rarity_id)?.color}>
					{rarityOf(selected.rarity_id)?.name}{#if boosterOf(selected.booster_id)}
						· Booster {boosterOf(selected.booster_id)?.name}{/if}
				</p>
				<h2>{selected.name}</h2>
				{#if selected.title}<p class="title">{selected.title}</p>{/if}
				{#if selected.subtitle}<p class="muted">{selected.subtitle}</p>{/if}
				{#if selected.description}<p>{selected.description}</p>{/if}
				<p class="muted">Exemplaires possédés : {counts.get(selected.id) ?? 0}</p>
				{#if (counts.get(selected.id) ?? 0) > 1}
					<button class="btn ghost" onclick={() => recycle(selected.id)} disabled={busy}>
						Recycler les doublons de cette carte
					</button>
				{/if}
				<a class="link" href="/personnage/{selected.character_id}">Voir toutes ses cartes</a>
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
		flex-wrap: wrap;
		align-items: center;
		gap: 12px;
		color: var(--muted);
	}
	.head strong {
		color: var(--fg);
	}
	.met,
	.coins {
		font-size: 0.78rem;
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
	.recycle {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 12px;
	}
	.recycle > div {
		font-size: 0.88rem;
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

	.roster {
		display: grid;
		gap: 26px;
	}
	.person {
		display: grid;
		gap: 12px;
	}
	.person-head {
		display: flex;
		align-items: center;
		flex-wrap: wrap;
		gap: 8px 14px;
		padding-bottom: 8px;
		border-bottom: 1px solid var(--line);
		text-decoration: none;
		color: inherit;
	}
	.person-head h2 {
		margin: 0;
		font-size: 1.25rem;
	}
	.mystery h2 {
		color: var(--mut);
	}
	.mystery .cat {
		color: var(--dim);
	}
	a.person-head:hover h2 {
		color: var(--acc2);
	}
	.cat {
		font-size: 0.7rem;
		text-transform: uppercase;
		letter-spacing: 0.08em;
		color: var(--teal);
	}
	.dots {
		display: flex;
		gap: 5px;
	}
	.dots i {
		width: 9px;
		height: 9px;
		border-radius: 50%;
		border: 1.5px solid var(--rc);
	}
	.dots i.got {
		background: var(--rc);
		box-shadow: 0 0 8px var(--rc);
	}
	.progress {
		margin-left: auto;
		font-size: 0.75rem;
		color: var(--muted);
	}
	.row {
		display: flex;
		gap: 22px;
		overflow-x: auto;
		padding: 10px 4px 6px;
	}
	.cell {
		position: relative;
		flex: none;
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
	.missing .set-name {
		font-size: 0.62rem;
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
	.kicker {
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.1em;
	}
	.title {
		font-weight: 700;
		font-size: 1.05rem;
	}
	.link {
		color: var(--acc2);
		font-size: 0.9rem;
	}
	.muted {
		color: var(--muted);
	}
	.ok {
		color: #9fe0b4;
	}
	.error {
		color: #ff8fa3;
	}
</style>

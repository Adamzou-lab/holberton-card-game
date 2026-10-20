<script>
	import { page } from '$app/state';
	import Card from '#lib/components/Card.svelte';
	import OwnersDialog from '#lib/components/OwnersDialog.svelte';
	import { countByCard } from '#lib/format.js';
	import {
		boosterOf,
		categoryOf,
		game,
		rarityLevel,
		rarityOf,
		withImageUrls,
		isCardVisible
	} from '#lib/game.svelte.js';
	import { supabase } from '#lib/supabase.js';

	const id = $derived(page.params.id ?? '');

	let character = $state(
		/** @type {{ id: string, name: string, category_id: string, promo: string | null } | null} */ (
			null
		)
	);
	let versions = $state(/** @type {any[]} */ ([]));
	let counts = $state(/** @type {Map<string, number>} */ (new Map()));
	let loading = $state(true);
	let error = $state('');
	let whoHas = $state(/** @type {any} */ (null));

	/** Rang du booster dans l'ordre de game.boosters (les boosters inconnus vont à la fin). @param {any} card */
	function boosterRank(card) {
		const i = game.boosters.findIndex((b) => b.id === card.booster_id);
		return i < 0 ? game.boosters.length : i;
	}

	/** @param {string} characterId @param {string} uid */
	async function load(characterId, uid) {
		loading = true;
		error = '';
		const [charRes, cardsRes] = await Promise.all([
			supabase
				.from('characters')
				.select('id, name, category_id, promo')
				.eq('id', characterId)
				.maybeSingle(),
			supabase
				.from('cards')
				.select(
					'id, character_id, booster_id, name, title, subtitle, description, rarity_id, image_path, is_active, stat_1, stat_2'
				)
				.eq('character_id', characterId)
		]);
		if (charRes.error || cardsRes.error) {
			error = 'Impossible de charger ce personnage.';
			loading = false;
			return;
		}
		character = charRes.data;
		const ids = cardsRes.data.map((c) => c.id);
		const mine = ids.length
			? await supabase.from('user_cards').select('card_id').eq('owner_id', uid).in('card_id', ids)
			: { data: [] };
		counts = countByCard(mine.data ?? []);
		// Une carte retirée du jeu reste visible pour ceux qui la possèdent. Les cartes d'un booster
		// secret restent cachées tant qu'on ne les a pas, même si la base les renvoie.
		const visible = cardsRes.data
			.filter((c) => isCardVisible(c, counts.has(c.id)))
			.sort(
				(a, b) =>
					boosterRank(a) - boosterRank(b) || rarityLevel(a.rarity_id) - rarityLevel(b.rarity_id)
			);
		versions = await withImageUrls(visible);
		loading = false;
	}

	$effect(() => {
		if (game.session && id) load(id, game.session.user.id);
	});

	const have = $derived(versions.filter((v) => counts.has(v.id)).length);
	/** Fiche verrouillée tant que le joueur n'a aucune carte de ce personnage. */
	const known = $derived(have > 0);
	const shownName = $derived(
		!character || !versions.length
			? 'Personnage introuvable'
			: known
				? character.name
				: 'Personnage mystère'
	);
</script>

<svelte:head>
	<title>{loading ? 'Personnage' : shownName} | Holberton's Card Game</title>
</svelte:head>

<a class="back mono" href="/collection">Collection</a>

{#if loading}
	<p class="muted">Chargement...</p>
{:else if error}
	<p class="error" role="alert">{error}</p>
{:else if !character || !versions.length}
	<section class="empty">
		<h1>Personnage introuvable</h1>
		<p class="muted">Ses cartes ne sont pas encore en jeu.</p>
	</section>
{:else}
	<header class="head">
		{#if known}
			<p class="mono kicker">
				{categoryOf(character.category_id)?.name ?? ''}{character.promo
					? ` · ${character.promo}`
					: ''}
			</p>
		{:else}
			<p class="mono kicker locked">Fiche verrouillée</p>
		{/if}
		<h1 class:mystery={!known}>{shownName}</h1>
		{#if !known}
			<p class="muted">Obtiens une de ses cartes dans un booster pour débloquer sa fiche.</p>
		{/if}
		<p class="progress">
			<span class="dots">
				{#each versions as v (v.id)}
					<i class:got={counts.has(v.id)} style:--rc={rarityOf(v.rarity_id)?.color}></i>
				{/each}
			</span>
			<span class="mono">{have} / {versions.length} cartes obtenues</span>
		</p>
	</header>

	<div class="gallery">
		{#each versions as card (card.id)}
			{@const rarity = rarityOf(card.rarity_id)}
			{@const booster = boosterOf(card.booster_id)}
			<article class="version" style:--rc={rarity?.color}>
				<div class="visual">
					{#if counts.has(card.id)}
						<Card {card} size="md" />
						{#if (counts.get(card.id) ?? 0) > 1}<span class="count">x{counts.get(card.id)}</span
							>{/if}
					{:else}
						<div class="missing">
							<span>?</span>
						</div>
					{/if}
				</div>
				<p class="mono rarity">
					{rarity?.name}{#if booster}
						· {booster.name}{/if}
				</p>
				{#if counts.has(card.id)}
					{#if card.title}<h2>{card.title}</h2>{/if}
					{#if card.description}<p class="desc">{card.description}</p>{/if}
				{:else}
					<h2 class="hidden-title">Carte à découvrir</h2>
					<button class="who-btn mono" onclick={() => (whoHas = card)}>Qui l'a ?</button>
				{/if}
			</article>
		{/each}
	</div>
{/if}

{#if whoHas}
	<OwnersDialog card={whoHas} mystery={!known} onclose={() => (whoHas = null)} />
{/if}

<style>
	.back {
		display: inline-block;
		margin-bottom: 18px;
		font-size: 0.75rem;
		text-transform: uppercase;
		letter-spacing: 0.08em;
		color: var(--muted);
		text-decoration: none;
	}
	.back::before {
		content: '← ';
	}
	.back:hover {
		color: var(--fg);
	}
	.head {
		display: grid;
		gap: 6px;
		margin-bottom: 30px;
	}
	.head h1 {
		margin: 0;
		font-size: clamp(2rem, 6vw, 3.2rem);
	}
	.kicker {
		margin: 0;
		font-size: 0.75rem;
		text-transform: uppercase;
		letter-spacing: 0.1em;
		color: var(--teal);
	}
	.progress {
		display: flex;
		align-items: center;
		gap: 12px;
		margin: 4px 0 0;
		color: var(--muted);
		font-size: 0.85rem;
	}
	.dots {
		display: flex;
		gap: 6px;
	}
	.dots i {
		width: 11px;
		height: 11px;
		border-radius: 50%;
		border: 1.5px solid var(--rc);
	}
	.dots i.got {
		background: var(--rc);
		box-shadow: 0 0 8px var(--rc);
	}
	.gallery {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(240px, 1fr));
		gap: 34px 24px;
		justify-items: center;
	}
	.version {
		display: grid;
		justify-items: center;
		align-content: start;
		gap: 6px;
		max-width: 260px;
		text-align: center;
	}
	.visual {
		position: relative;
		margin-bottom: 8px;
	}
	.locked {
		color: var(--mut);
	}
	h1.mystery {
		color: var(--fg2);
	}
	.rarity {
		margin: 0;
		font-size: 0.72rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.1em;
		color: var(--rc);
	}
	.version h2 {
		margin: 0;
		font-size: 1.05rem;
	}
	.hidden-title {
		color: var(--muted);
	}
	.desc {
		margin: 0;
		font-size: 0.85rem;
		line-height: 1.45;
		color: var(--fg2);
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
	.missing {
		width: 220px;
		aspect-ratio: 63 / 88;
		border-radius: 13px;
		display: grid;
		place-items: center;
		border: 2px dashed color-mix(in srgb, var(--rc) 50%, transparent);
		background:
			radial-gradient(
				circle at 50% 40%,
				color-mix(in srgb, var(--rc) 12%, transparent),
				transparent 70%
			),
			rgb(255 255 255 / 3%);
		color: rgb(255 255 255 / 22%);
	}
	.missing span {
		font-size: 3.6rem;
		font-weight: 900;
	}
	.who-btn {
		margin-top: 4px;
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
	.empty {
		display: grid;
		gap: 8px;
	}
	.empty h1 {
		margin: 0;
	}
	.muted {
		margin: 0;
		color: var(--muted);
	}
	.error {
		color: #ff8fa3;
	}
</style>

<script>
	import Card from '#lib/components/Card.svelte';
	import MiniPack from '#lib/components/MiniPack.svelte';
	import { boosterOdds } from '#lib/boosters.js';
	import { formatCoins } from '#lib/coins.js';
	import { useServerClock } from '#lib/clock.svelte.js';
	import { countByCard, formatCountdown, timeAgo } from '#lib/format.js';
	import {
		boosterOf,
		game,
		rarityLevel,
		rarityOf,
		withImageUrls,
		isCardVisible
	} from '#lib/game.svelte.js';
	import { supabase } from '#lib/supabase.js';

	/**
	 * @typedef {{
	 *   pulled_at: string, player_id: string, username: string, nickname: string,
	 *   avatar_url: string | null, card_id: string, character_id: string, booster_id: string,
	 *   name: string,
	 *   title: string | null, rarity_id: string, image_path: string | null,
	 *   known: boolean, image_url?: string | null
	 * }} Pull
	 * @typedef {{
	 *   player_id: string, username: string, nickname: string, avatar_url: string | null,
	 *   distinct_cards: number, total_cards: number
	 * }} Collector
	 */

	const clock = useServerClock();
	const uid = $derived(game.session?.user.id ?? '');

	let loaded = $state(false);
	let best = $state(/** @type {any[]} */ ([]));
	let stats = $state({ owned: 0, total: 0, met: 0, characters: 0 });
	let met = $state(/** @type {Set<string>} */ (new Set()));
	let pulls = $state(/** @type {Pull[]} */ ([]));
	let top = $state(/** @type {Collector[]} */ ([]));
	/** Nombre de boosters ouverts par type, pour mettre en avant le préféré. */
	let opened = $state(/** @type {Map<string, number>} */ (new Map()));

	/** @param {string} id */
	async function loadCollection(id) {
		const [cardsRes, mineRes, openingsRes] = await Promise.all([
			supabase
				.from('cards')
				.select(
					'id, character_id, booster_id, name, title, subtitle, rarity_id, image_path, is_active, stat_1, stat_2'
				),
			supabase.from('user_cards').select('card_id, obtained_at').eq('owner_id', id),
			supabase.from('booster_openings').select('booster_id').eq('user_id', id)
		]);
		// Erreur réseau : on garde l'affichage précédent et on réessaiera à la minute suivante.
		if (cardsRes.error || mineRes.error) throw new Error('collection');
		collectionOk = true;
		/** @type {Map<string, number>} */
		const byBooster = new Map();
		for (const { booster_id } of openingsRes.data ?? []) {
			if (booster_id) byBooster.set(booster_id, (byBooster.get(booster_id) ?? 0) + 1);
		}
		opened = byBooster;
		const mine = mineRes.data ?? [];
		const counts = countByCard(mine);
		/** @type {Map<string, string>} */
		const lastObtained = new Map();
		for (const row of mine) {
			if ((lastObtained.get(row.card_id) ?? '') < row.obtained_at)
				lastObtained.set(row.card_id, row.obtained_at);
		}
		// Comme dans la collection : une carte retirée du jeu reste visible pour ceux qui l'ont,
		// et celles d'un booster secret restent cachées tant qu'on ne les a pas.
		const visible = (cardsRes.data ?? []).filter((c) => isCardVisible(c, counts.has(c.id)));
		const owned = visible.filter((c) => counts.has(c.id));
		met = new Set(owned.map((c) => c.character_id));
		stats = {
			owned: owned.length,
			total: visible.length,
			met: met.size,
			characters: new Set(visible.map((c) => c.character_id)).size
		};
		const top3 = [...owned]
			.sort(
				(a, b) =>
					rarityLevel(b.rarity_id) - rarityLevel(a.rarity_id) ||
					(lastObtained.get(b.id) ?? '').localeCompare(lastObtained.get(a.id) ?? '')
			)
			.slice(0, 3);
		best = await withImageUrls(top3);
	}

	async function loadFeed() {
		const [pullsRes, topRes] = await Promise.all([
			supabase.rpc('recent_big_pulls', { p_limit: 12 }),
			supabase.rpc('top_collectors', { p_limit: 3 })
		]);
		// Sur une erreur, le fil et le podium précédents restent affichés.
		if (pullsRes.error || topRes.error) return;
		// Pas de spoil : le serveur ne donne le nom et la photo que des cartes qu'on possède.
		const list = /** @type {Pull[]} */ (pullsRes.data ?? []).map((p) => ({
			...p,
			known: p.name != null
		}));
		pulls = await withImageUrls(list);
		top = /** @type {Collector[]} */ (topRes.data ?? []);
	}

	/** Faux tant que la collection n'a pas pu être chargée : on la redemande chaque minute. */
	let collectionOk = false;

	$effect(() => {
		if (!uid) return;
		const id = uid;
		loadCollection(id)
			.catch(() => {})
			.then(loadFeed)
			.finally(() => (loaded = collectionOk));
		const timer = setInterval(async () => {
			if (!collectionOk) await loadCollection(id).catch(() => {});
			loaded = collectionOk;
			await loadFeed();
		}, 60_000);
		return () => clearInterval(timer);
	});

	const remaining = $derived(game.nextBoosterAt - clock.now);
	const ready = $derived(remaining <= 0);
	const progress = $derived(
		Math.min(1, Math.max(0, 1 - remaining / Math.max(1, game.boosterCooldownMs)))
	);
	const hours = $derived(
		(Math.round((game.boosterCooldownMs / 3_600_000) * 10) / 10).toLocaleString('fr-FR')
	);
	const topRarity = $derived(game.rarities.at(-1));
	/** Boosters qu'on peut choisir, et celui mis en avant : le plus ouvert, sinon le premier. */
	const boosters = $derived(game.boosters.filter((b) => b.is_active));
	const featured = $derived.by(() => {
		const open = boosters.filter((b) => b.available);
		const list = open.length ? open : boosters;
		return [...list].sort((a, b) => (opened.get(b.id) ?? 0) - (opened.get(a.id) ?? 0))[0];
	});
	const featuredColor = $derived(featured?.color ?? '#e1003c');
	/** Aucun booster actif : l'admin a fermé l'ouverture (avant un lancement par exemple). */
	const closed = $derived(game.catalogLoaded && boosters.length === 0);

	// Vitrine « Choisis ton booster » : les boosters ouverts, ou tous en « bientôt » si c'est fermé.
	const shelf = $derived(
		(closed ? game.boosters : boosters).map((b) => ({ ...b, open: !closed && b.available }))
	);
	let pickId = $state(/** @type {string | null} */ (null));
	const pick = $derived(
		shelf.find((b) => b.id === pickId) ?? shelf.find((b) => b.id === featured?.id) ?? shelf[0]
	);
	const pickOdds = $derived(boosterOdds(game.rarities, pick?.rarity_ids));
	const bigRarities = $derived(
		game.rarities
			.slice(-2)
			.map((r) => (/[sx]$/.test(r.name) ? r.name : `${r.name}s`))
			.join(' et ')
	);
	/** Trois places dans l'éventail : les meilleures cartes, sinon des cartes face cachée. */
	const fan = $derived(
		[0, 1, 2].map((i) => best[i] ?? { name: '', rarity_id: game.rarities[0]?.id ?? '' })
	);
	/** Podium dans l'ordre d'affichage : 2e, 1er, 3e. */
	const podium = $derived(
		[top[1], top[0], top[2]].map((p, i) => p && { ...p, place: [2, 1, 3][i] }).filter(Boolean)
	);

	const RING = 2 * Math.PI * 16;

	/** @type {Record<string, string>} */
	const ICONS = {
		pack: 'M7 3h10l1.5 3v15h-13V6z M5.5 6h13 M12 10.5v6 M9 13.5h6',
		cards: 'M9 3.5h10v14H9z M5 7v13.5h10',
		user: 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8z M4.5 21c1.4-3.8 4.3-5.8 7.5-5.8s6.1 2 7.5 5.8',
		star: 'M12 3.5l2.5 5.3 5.8.7-4.3 4 1.1 5.8L12 16.5l-5.1 2.8 1.1-5.8-4.3-4 5.8-.7z',
		swap: 'M4 8.5h14l-3.5-3.5 M20 15.5H6l3.5 3.5',
		friends:
			'M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7z M2.5 20c1-3.4 3.6-5.2 6.5-5.2s5.5 1.8 6.5 5.2 M15.5 4.3a3.5 3.5 0 0 1 0 6.4 M17.5 14.9c2 .6 3.3 2.3 4 5.1',
		coin: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18z M12 16.5a4.5 4.5 0 1 0 0-9 4.5 4.5 0 0 0 0 9z'
	};
</script>

{#snippet icon(/** @type {string} */ name)}
	<svg viewBox="0 0 24 24" aria-hidden="true"><path d={ICONS[name]} /></svg>
{/snippet}

<section class="banner" style:--bc={featuredColor}>
	<span class="seahorse watermark" aria-hidden="true"></span>
	<div class="banner-text">
		{#if closed}
			<p class="kicker mono">Boosters · fermés</p>
			<h1>Bientôt</h1>
			<p class="lead">
				Les boosters ne sont pas encore ouverts. Prépare-toi, l'ouverture arrive très vite.
			</p>
		{:else}
			<p class="kicker mono">
				{opened.size ? 'Ton booster préféré' : 'Booster'} · gratuit
			</p>
			<h1>{featured?.name ?? 'Holberton'}</h1>
			<p class="lead">
				{#if featured?.tagline}{featured.tagline}.{/if}
				{game.boosterSize} cartes toutes les {hours} h, au choix parmi {boosters.length} booster{boosters.length >
				1
					? 's'
					: ''}.
			</p>
		{/if}
		<div class="actions">
			{#if closed}
				<!-- Rien à ouvrir tant que l'admin n'a pas rouvert les boosters. -->
			{:else if ready}
				<a class="btn big" href="/booster?b={featured?.id ?? ''}">Ouvrir le booster</a>
			{:else}
				<a
					class="wait"
					href="/booster?b={featured?.id ?? ''}"
					aria-label="Prochain booster dans {formatCountdown(remaining)}"
				>
					<svg viewBox="0 0 40 40" aria-hidden="true">
						<circle class="track" cx="20" cy="20" r="16" />
						<circle
							class="fill"
							cx="20"
							cy="20"
							r="16"
							stroke-dasharray={RING}
							stroke-dashoffset={RING * (1 - progress)}
						/>
					</svg>
					<span>
						<small class="mono">Prochain booster</small>
						<b class="mono">{formatCountdown(remaining)}</b>
					</span>
				</a>
			{/if}
			<a class="btn ghost" href="/collection">Ma collection</a>
		</div>
		{#if boosters.length > 1}
			<nav class="booster-links" aria-label="Les boosters">
				{#each boosters as b (b.id)}
					<a href="/booster?b={b.id}" style:--lc={b.color} class:soon={!b.available}>
						<i></i>{b.name}
					</a>
				{/each}
			</nav>
		{/if}
	</div>
	<div class="banner-art" aria-hidden={!best.length}>
		{#each fan as card, i (i)}
			<div class="fan-card">
				<Card
					{card}
					size="sm"
					faceDown={!best[i]}
					interactive={false}
					aura={i === 0 && !!best[0]}
				/>
			</div>
		{/each}
	</div>
</section>

<div class="chips">
	{#if (game.profile?.gift_boosters ?? 0) > 0}
		<a class="chip action" href="/booster" style:--cc="#2fb36b">
			<i>{@render icon('pack')}</i>
			<b class="mono">{game.profile?.gift_boosters}</b>
			<span
				>booster{(game.profile?.gift_boosters ?? 0) > 1 ? 's' : ''} offert{(game.profile
					?.gift_boosters ?? 0) > 1
					? 's'
					: ''}</span
			>
			<em>Ouvrir</em>
		</a>
	{/if}
	{#if game.announcements.length}
		<button
			class="chip action"
			style:--cc="var(--acc2)"
			onclick={() => (game.showAnnouncements = true)}
		>
			<i>{@render icon('star')}</i>
			<b class="mono">{game.announcements.length}</b>
			<span>annonce{game.announcements.length > 1 ? 's' : ''} en cours</span>
			<em>Voir</em>
		</button>
	{/if}
	<a class="chip" href="/booster" style:--cc="var(--gold)">
		<i>{@render icon('pack')}</i>
		<b class="mono">{closed ? 'fermé' : ready ? 'prêt' : formatCountdown(remaining)}</b>
		<span
			>{closed
				? 'les boosters ouvrent bientôt'
				: ready
					? 'booster à ouvrir'
					: 'avant le prochain booster'}</span
		>
	</a>
	<a class="chip" href="/collection" style:--cc="var(--acc2)">
		<i>{@render icon('cards')}</i>
		<b class="mono">{loaded ? `${stats.owned}/${stats.total}` : '...'}</b>
		<span>cartes</span>
	</a>
	<a class="chip" href="/collection" style:--cc="var(--teal)">
		<i>{@render icon('user')}</i>
		<b class="mono">{loaded ? `${stats.met}/${stats.characters}` : '...'}</b>
		<span>personnages rencontrés</span>
	</a>
	<a class="chip" href="/collection" style:--cc="var(--gold)">
		<i>{@render icon('coin')}</i>
		<b class="mono">{formatCoins(game.profile?.hippo_coins)}</b>
		<span>Hippo Coins</span>
	</a>
	{#if game.pityLeft != null && topRarity}
		<div class="chip" style:--cc={topRarity.color}>
			<i>{@render icon('star')}</i>
			<b class="mono">{game.pityLeft}</b>
			<span>booster{game.pityLeft > 1 ? 's' : ''} avant la garantie</span>
		</div>
	{/if}
	{#if game.pendingTrades > 0}
		<a class="chip action" href="/echanges" style:--cc="#9fe0b4">
			<i>{@render icon('swap')}</i>
			<b class="mono">{game.pendingTrades}</b>
			<span>offre{game.pendingTrades > 1 ? 's' : ''} reçue{game.pendingTrades > 1 ? 's' : ''}</span>
			<em>Voir</em>
		</a>
	{/if}
	{#if game.pendingFriends > 0}
		<a class="chip action" href="/amis" style:--cc="#b072ff">
			<i>{@render icon('friends')}</i>
			<b class="mono">{game.pendingFriends}</b>
			<span>demande{game.pendingFriends > 1 ? 's' : ''} d'ami</span>
			<em>Voir</em>
		</a>
	{/if}
</div>

<section class="steps">
	<article>
		<span class="num">01</span>
		<h2>Ouvre tes boosters</h2>
		<p>
			{game.boosterSize} cartes gratuites toutes les {hours} h, dans le booster de ton choix : chacun
			a ses propres cartes.
			{#if game.pityLeft != null}
				Sa plus haute rareté est garantie si elle tarde trop à sortir.
			{/if}
		</p>
	</article>
	<article>
		<span class="num">02</span>
		<h2>Complète tes personnages</h2>
		<p>
			Chaque personnage existe en plusieurs raretés, avec une photo et un titre différents. Tire sa
			première carte pour débloquer sa fiche.
		</p>
	</article>
	<article>
		<span class="num">03</span>
		<h2>Échange avec tes amis</h2>
		<p>
			Ajoute tes amis par pseudo, propose des échanges ou offre-leur tes doublons. Recycle tes
			doublons en Hippo Coins pour acheter des boosters en plus.
		</p>
	</article>
</section>

{#if shelf.length}
	<section class="showcase" style:--pc={pick?.color ?? '#e1003c'}>
		<header class="section-head">
			<div>
				<p class="kicker mono">Boosters</p>
				<h2>Choisis ton booster</h2>
			</div>
		</header>
		<div class="show-in">
			<div class="shelf" role="group" aria-label="Les boosters">
				{#each shelf as b, i (b.id)}
					<button
						class="pk"
						class:on={b.id === pick?.id}
						class:dim={!b.open}
						style:--pc={b.color}
						style:--i={i}
						aria-pressed={b.id === pick?.id}
						onclick={() => (pickId = b.id)}
					>
						<span class="pk-glow" aria-hidden="true"></span>
						<span class="pk-3d">
							<span class="pk-spin" style:--sheen-delay="{i * 0.9}s">
								<MiniPack
									color={b.color}
									name={b.name}
									count={game.boosterSize}
									secret={b.is_secret}
								/>
							</span>
						</span>
						<span class="pk-name">{b.name}</span>
						<span class="pk-price mono" class:gratis={b.open}>{b.open ? 'Gratuit' : 'Bientôt'}</span
						>
					</button>
				{/each}
			</div>
			{#if pick}
				<aside class="detail">
					<p class="kicker mono">{pick.is_secret ? 'Booster secret' : 'Booster'}</p>
					<h3>{pick.name}</h3>
					{#if pick.tagline}<p class="detail-sub">{pick.tagline}</p>{/if}
					<dl class="facts">
						<div>
							<dt class="mono">{game.boosterSize}</dt>
							<dd>cartes par booster</dd>
						</div>
						<div>
							<dt class="mono">{hours} h</dt>
							<dd>entre deux gratuits</dd>
						</div>
						<div>
							<dt class="mono">{formatCoins(game.boosterPrice)}</dt>
							<dd>le booster en plus</dd>
						</div>
					</dl>
					{#if pick.is_secret}
						<p class="detail-sub">Contenu secret : ses cartes se découvrent en l'ouvrant.</p>
					{:else if pickOdds.length}
						<ul class="rates" aria-label="Chance par carte">
							{#each pickOdds as o (o.id)}
								<li style:--rc={o.color}>
									<span>{o.name}</span>
									<i style:width="{Math.max(2, Number(o.pct.replace(',', '.')))}%"></i>
									<b class="mono">{o.pct} %</b>
								</li>
							{/each}
						</ul>
					{/if}
					{#if pick.open}
						<a class="btn big" href="/booster?b={pick.id}">Ouvrir {pick.name}</a>
					{:else}
						<p class="soon mono">
							{closed ? 'Les boosters ouvrent bientôt' : 'Ce booster arrive bientôt'}
						</p>
					{/if}
				</aside>
			{/if}
		</div>
	</section>
{/if}

<section class="pulls">
	<header class="section-head">
		<div>
			<p class="kicker mono live">En direct · {bigRarities}</p>
			<h2>Gros tirages</h2>
		</div>
	</header>
	{#if !pulls.length}
		<p class="muted">
			{loaded ? 'Aucun gros tirage pour le moment. Le premier sera peut-être le tien.' : '...'}
		</p>
	{:else}
		<div class="pull-row">
			{#each pulls as p, i (`${p.card_id}-${p.pulled_at}-${i}`)}
				{@const rarity = rarityOf(p.rarity_id)}
				<article class="pull" style:--rc={rarity?.color}>
					<Card
						card={p.known ? { ...p, image_url: p.image_url } : { name: '', rarity_id: p.rarity_id }}
						size="xs"
						faceDown={!p.known}
						glow={!p.known}
						interactive={false}
					/>
					<p class="mono pull-rarity">{rarity?.name}</p>
					{#if boosterOf(p.booster_id)}
						<p class="mono pull-set" style:color={boosterOf(p.booster_id)?.color}>
							{boosterOf(p.booster_id)?.name}
						</p>
					{/if}
					<p class="pull-name">{p.known ? p.name : 'Carte mystère'}</p>
					<a
						class="pull-player"
						href={p.player_id === uid ? '/collection' : `/joueur/${p.player_id}`}
					>
						{p.player_id === uid ? 'toi' : `@${p.nickname}`}
					</a>
					<p class="mono pull-time">{timeAgo(p.pulled_at, clock.now)}</p>
				</article>
			{/each}
		</div>
	{/if}
</section>

<section class="top">
	<header class="section-head">
		<div>
			<p class="kicker mono">Classement</p>
			<h2>Top collectionneurs</h2>
		</div>
	</header>
	{#if !podium.length}
		<p class="muted">{loaded ? "Personne n'a encore de carte." : '...'}</p>
	{:else}
		<ol class="podium">
			{#each podium as p (p.player_id)}
				<li class="step p{p.place}">
					<a href={p.player_id === uid ? '/collection' : `/joueur/${p.player_id}`}>
						<span class="avatar">
							{#if p.avatar_url}<img src={p.avatar_url} alt="" />{:else}{p.username.charAt(0)}{/if}
						</span>
						<strong>{p.username}</strong>
						<span class="mono handle">@{p.nickname}</span>
						<span class="mono score">{p.distinct_cards} cartes différentes</span>
					</a>
					<div class="block mono">{p.place}</div>
				</li>
			{/each}
		</ol>
	{/if}
</section>

<style>
	/* ---------- Bannière ---------- */
	.banner {
		position: relative;
		overflow: hidden;
		display: grid;
		grid-template-columns: minmax(0, 1.1fr) minmax(0, 1fr);
		align-items: center;
		gap: 24px;
		padding: clamp(24px, 4vw, 44px);
		border-radius: var(--r-xl);
		border: 1px solid color-mix(in srgb, var(--bc) 35%, transparent);
		background:
			radial-gradient(
				circle at 78% 50%,
				color-mix(in srgb, var(--bc) 38%, transparent),
				transparent 55%
			),
			radial-gradient(circle at 10% 0%, rgb(245 197 24 / 10%), transparent 45%),
			linear-gradient(135deg, color-mix(in srgb, var(--bc) 10%, #121117), #100e13 60%, #0e0d12);
		box-shadow: 0 30px 80px rgb(0 0 0 / 40%);
	}
	.watermark {
		position: absolute;
		right: -40px;
		top: -30px;
		height: 135%;
		color: rgb(255 255 255 / 4%);
		transform: rotate(-10deg);
		pointer-events: none;
	}
	.banner-text {
		position: relative;
		display: grid;
		gap: 14px;
		justify-items: start;
	}
	.kicker {
		margin: 0;
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.14em;
		color: var(--gold);
	}
	.banner h1 {
		margin: 0;
		font-size: clamp(2.6rem, 7vw, 4.4rem);
		line-height: 0.95;
		letter-spacing: -0.03em;
	}
	.lead {
		margin: 0;
		max-width: 42ch;
		color: var(--fg2);
		line-height: 1.5;
	}
	.actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 12px;
		margin-top: 6px;
	}
	.btn.big {
		padding: 15px 28px;
		font-size: 1.05rem;
		background: linear-gradient(180deg, #ffd84d, var(--gold) 60%);
		color: #1b1400;
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 45%),
			0 10px 30px rgb(245 197 24 / 30%);
	}
	.wait {
		display: flex;
		align-items: center;
		gap: 12px;
		padding: 8px 18px 8px 8px;
		border-radius: var(--r-pill);
		background: rgb(14 13 18 / 70%);
		border: 1px solid var(--line2);
		color: inherit;
		text-decoration: none;
	}
	.wait svg {
		width: 44px;
		height: 44px;
		transform: rotate(-90deg);
	}
	.wait circle {
		fill: none;
		stroke-width: 4;
	}
	.track {
		stroke: var(--line2);
	}
	.fill {
		stroke: var(--gold);
		stroke-linecap: round;
		transition: stroke-dashoffset 1s linear;
	}
	.wait span {
		display: grid;
	}
	.wait small {
		font-size: 0.66rem;
		text-transform: uppercase;
		letter-spacing: 0.08em;
		color: var(--mut);
	}
	.wait b {
		font-size: 1.1rem;
	}
	.banner-art {
		position: relative;
		height: 260px;
		display: grid;
		place-items: center;
	}
	/* La meilleure carte au centre, les deux suivantes de part et d'autre. */
	.fan-card {
		position: absolute;
		z-index: 1;
		filter: drop-shadow(0 18px 30px rgb(0 0 0 / 55%));
	}
	.fan-card:nth-child(1) {
		transform: scale(1.14);
		z-index: 2;
	}
	.fan-card:nth-child(2) {
		transform: translateX(-92px) translateY(14px) rotate(-9deg);
	}
	.fan-card:nth-child(3) {
		transform: translateX(92px) translateY(14px) rotate(9deg);
	}

	/* ---------- Compteurs ---------- */
	.chips {
		display: flex;
		flex-wrap: wrap;
		gap: 10px;
		margin: 16px 0 44px;
	}
	.chip {
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 8px 14px 8px 8px;
		border-radius: var(--r-lg);
		background: var(--panel);
		border: 1px solid var(--line2);
		color: inherit;
		text-decoration: none;
		font-size: 0.85rem;
	}
	button.chip {
		font: inherit;
		cursor: pointer;
	}
	a.chip:hover,
	button.chip:hover {
		border-color: color-mix(in srgb, var(--cc) 50%, var(--line2));
	}
	.chip i {
		width: 30px;
		height: 30px;
		display: grid;
		place-items: center;
		border-radius: var(--r-sm);
		background: color-mix(in srgb, var(--cc) 16%, transparent);
		color: var(--cc);
	}
	.chip svg {
		width: 18px;
		height: 18px;
		fill: none;
		stroke: currentColor;
		stroke-width: 1.8;
		stroke-linecap: round;
		stroke-linejoin: round;
	}
	.chip b {
		color: var(--cc);
		font-size: 0.95rem;
	}
	.chip span {
		color: var(--fg2);
	}
	.chip em {
		margin-left: 4px;
		padding: 4px 10px;
		border-radius: var(--r-pill);
		background: color-mix(in srgb, var(--cc) 22%, transparent);
		color: var(--cc);
		font-style: normal;
		font-weight: 700;
		font-size: 0.75rem;
	}

	/* ---------- 01 · 02 · 03 ---------- */
	.steps {
		display: grid;
		grid-template-columns: repeat(3, minmax(0, 1fr));
		gap: 28px;
		margin-bottom: 56px;
	}
	.num {
		display: block;
		font-family: var(--disp);
		font-weight: 800;
		font-size: 2.6rem;
		line-height: 1;
		color: var(--acc2);
	}
	.steps h2 {
		margin: 8px 0 6px;
		font-size: 1.1rem;
	}
	.steps p {
		margin: 0;
		color: var(--fg2);
		font-size: 0.9rem;
		line-height: 1.55;
	}

	/* ---------- Choisis ton booster ---------- */
	.showcase {
		margin-bottom: 56px;
		padding: 34px clamp(16px, 3vw, 34px) 38px;
		border-radius: var(--r-xl);
		border: 1px solid var(--line2);
		background:
			radial-gradient(
				60% 70% at 32% 62%,
				color-mix(in srgb, var(--pc) 18%, transparent),
				transparent 70%
			),
			linear-gradient(180deg, #0b0a0f, #09080c);
		transition: background 0.6s;
	}
	.show-in {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 30px 48px;
	}
	.shelf {
		--pw: 128px;
		flex: 999 1 520px;
		min-width: 0;
		display: flex;
		justify-content: safe center;
		align-items: flex-end;
		gap: 22px;
		padding: 16px 8px 0;
		overflow-x: auto;
		scroll-snap-type: x mandatory;
	}
	.pk {
		position: relative;
		flex: none;
		width: var(--pw);
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 8px;
		padding: 0 0 4px;
		border: 0;
		background: none;
		color: inherit;
		font: inherit;
		cursor: pointer;
		perspective: 900px;
		scroll-snap-align: center;
		filter: brightness(0.62) saturate(0.85);
		transition:
			width 0.5s cubic-bezier(0.2, 0.8, 0.2, 1),
			filter 0.4s;
		animation: rise 0.7s cubic-bezier(0.2, 0.8, 0.2, 1) both;
		animation-delay: calc(var(--i) * 90ms);
	}
	.pk:hover {
		filter: brightness(0.88);
	}
	.pk.on {
		width: calc(var(--pw) * 1.3);
		filter: none;
		z-index: 2;
	}
	.pk.dim:not(.on) {
		filter: brightness(0.42) saturate(0.4);
	}
	.pk:focus-visible {
		outline: 2px solid var(--pc);
		outline-offset: 6px;
		border-radius: 14px;
	}
	.pk-3d {
		position: relative;
		z-index: 1;
		width: 100%;
		transform-style: preserve-3d;
		transform: rotateY(22deg);
		transition: transform 0.5s cubic-bezier(0.2, 0.8, 0.2, 1);
	}
	.pk:hover .pk-3d {
		transform: rotateY(0deg) translateY(-10px);
	}
	.pk.on .pk-3d {
		transform: none;
	}
	.pk-spin {
		display: block;
		transform-style: preserve-3d;
	}
	/* Le booster choisi se balance doucement, comme sur un présentoir. */
	.pk.on .pk-spin {
		animation: spin 6s ease-in-out infinite;
	}
	.pk.on:hover .pk-spin {
		animation-play-state: paused;
	}
	.pk-glow {
		position: absolute;
		inset: auto 8% 30px;
		height: 22%;
		border-radius: 50%;
		pointer-events: none;
	}
	.pk.on .pk-glow {
		inset: -8% -14% 18%;
		height: auto;
		background: radial-gradient(
			closest-side,
			color-mix(in srgb, var(--pc) 45%, transparent),
			transparent 75%
		);
	}
	.pk-name {
		font-weight: 800;
		font-size: 0.9rem;
	}
	.pk-price {
		font-size: 0.72rem;
		color: var(--fg2);
	}
	.pk-price.gratis {
		color: var(--acc2);
	}
	@keyframes spin {
		0%,
		100% {
			transform: rotateY(-14deg) rotateX(2deg);
		}
		50% {
			transform: rotateY(14deg) rotateX(-2deg);
		}
	}
	@keyframes rise {
		from {
			opacity: 0;
			transform: translateY(28px);
		}
	}
	.detail {
		flex: 1 1 280px;
		display: grid;
		gap: 12px;
		align-content: start;
		max-width: 420px;
	}
	.detail .kicker {
		color: var(--pc);
	}
	.detail h3 {
		margin: 0;
		font-size: clamp(1.6rem, 4vw, 2.2rem);
		letter-spacing: -0.02em;
	}
	.detail-sub {
		margin: 0;
		color: var(--fg2);
		line-height: 1.5;
	}
	.facts {
		display: grid;
		grid-template-columns: repeat(3, minmax(0, 1fr));
		gap: 10px;
		margin: 4px 0;
	}
	.facts div {
		padding: 10px 12px;
		border-radius: var(--r-md);
		background: rgb(255 255 255 / 4%);
		border: 1px solid var(--line2);
	}
	.facts dt {
		font-weight: 700;
		color: var(--fg);
	}
	.facts dd {
		margin: 2px 0 0;
		font-size: 0.72rem;
		color: var(--mut);
	}
	.rates {
		display: grid;
		gap: 6px;
		margin: 0;
		padding: 0;
		list-style: none;
		font-size: 0.82rem;
	}
	.rates li {
		display: grid;
		grid-template-columns: 90px 1fr 56px;
		align-items: center;
		gap: 10px;
	}
	.rates span {
		color: var(--rc);
		font-weight: 700;
	}
	.rates i {
		height: 6px;
		border-radius: 6px;
		background: var(--rc);
		box-shadow: 0 0 8px color-mix(in srgb, var(--rc) 60%, transparent);
	}
	.rates b {
		text-align: right;
		color: var(--fg2);
		font-size: 0.75rem;
	}
	.detail .btn.big {
		justify-self: start;
		margin-top: 4px;
	}
	.soon {
		margin: 4px 0 0;
		font-size: 0.8rem;
		text-transform: uppercase;
		letter-spacing: 0.08em;
		color: var(--gold);
	}
	@media (prefers-reduced-motion: reduce) {
		.pk,
		.pk.on .pk-spin {
			animation: none;
		}
	}

	/* ---------- Gros tirages ---------- */
	.section-head {
		display: flex;
		align-items: flex-end;
		justify-content: space-between;
		margin-bottom: 16px;
	}
	.section-head h2 {
		margin: 4px 0 0;
		font-size: clamp(1.5rem, 4vw, 2rem);
	}
	.live {
		display: flex;
		align-items: center;
		gap: 8px;
		color: var(--acc2);
	}
	.live::before {
		content: '';
		width: 8px;
		height: 8px;
		border-radius: 50%;
		background: var(--acc2);
		box-shadow: 0 0 10px var(--acc2);
		animation: pulse 1.6s ease-in-out infinite;
	}
	@keyframes pulse {
		50% {
			opacity: 0.35;
		}
	}
	.pulls {
		margin-bottom: 56px;
	}
	.pull-row {
		display: flex;
		gap: 14px;
		overflow-x: auto;
		padding: 6px 2px 10px;
	}
	.pull {
		flex: none;
		width: 140px;
		display: grid;
		justify-items: center;
		gap: 4px;
		padding: 14px 10px 12px;
		border-radius: var(--r-lg);
		background: linear-gradient(
			180deg,
			color-mix(in srgb, var(--rc) 12%, var(--panel)),
			var(--panel)
		);
		border: 1px solid color-mix(in srgb, var(--rc) 35%, var(--line2));
		text-align: center;
	}
	.pull p {
		margin: 0;
	}
	.pull-set {
		font-size: 0.6rem;
		text-transform: uppercase;
		letter-spacing: 0.08em;
	}
	.booster-links {
		display: flex;
		flex-wrap: wrap;
		gap: 6px 14px;
		margin-top: 4px;
	}
	.booster-links a {
		display: flex;
		align-items: center;
		gap: 6px;
		font-size: 0.8rem;
		font-weight: 700;
		color: var(--fg2);
		text-decoration: none;
	}
	.booster-links a:hover {
		color: var(--fg);
	}
	.booster-links a.soon {
		opacity: 0.55;
	}
	.booster-links i {
		width: 9px;
		height: 9px;
		border-radius: 3px;
		background: var(--lc);
		box-shadow: 0 0 8px var(--lc);
	}
	.pull-rarity {
		margin-top: 8px !important;
		font-size: 0.64rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.1em;
		color: var(--rc);
	}
	.pull-name {
		max-width: 100%;
		display: -webkit-box;
		-webkit-box-orient: vertical;
		-webkit-line-clamp: 2;
		line-clamp: 2;
		overflow: hidden;
		font-weight: 700;
		font-size: 0.9rem;
		line-height: 1.25;
	}
	.pull-player {
		font-size: 0.8rem;
		color: var(--fg2);
		text-decoration: none;
	}
	.pull-player:hover {
		color: var(--fg);
	}
	.pull-time {
		font-size: 0.66rem;
		color: var(--mut);
	}

	/* ---------- Podium ---------- */
	.top {
		margin-bottom: 40px;
	}
	.podium {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
		grid-template-columns: repeat(3, minmax(0, 200px));
		justify-content: center;
		align-items: end;
		gap: 14px;
	}
	.step {
		display: grid;
		gap: 10px;
	}
	.step a {
		display: grid;
		justify-items: center;
		gap: 3px;
		color: inherit;
		text-decoration: none;
		text-align: center;
	}
	.avatar {
		width: 56px;
		height: 56px;
		display: grid;
		place-items: center;
		overflow: hidden;
		margin-bottom: 6px;
		border-radius: 50%;
		background: var(--raise);
		font-weight: 800;
		text-transform: uppercase;
		box-shadow: 0 0 0 3px var(--pc, var(--line2));
	}
	.avatar img {
		width: 100%;
		height: 100%;
		object-fit: cover;
	}
	.step strong {
		max-width: 100%;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.handle {
		font-size: 0.72rem;
		color: var(--mut);
	}
	.score {
		font-size: 0.72rem;
		color: var(--fg2);
	}
	.block {
		display: grid;
		place-items: center;
		border-radius: var(--r-md) var(--r-md) 0 0;
		background: linear-gradient(
			180deg,
			color-mix(in srgb, var(--pc) 30%, var(--panel)),
			var(--panel)
		);
		border: 1px solid color-mix(in srgb, var(--pc) 45%, var(--line2));
		border-bottom: 0;
		font-size: 1.6rem;
		font-weight: 800;
		color: var(--pc);
	}
	.p1 {
		--pc: var(--gold);
		grid-column: 2;
	}
	.p2 {
		--pc: #c9cdd6;
		grid-column: 1;
	}
	.p3 {
		--pc: #d08a4e;
		grid-column: 3;
	}
	.step {
		grid-row: 1;
	}
	.p1 .block {
		height: 110px;
	}
	.p2 .block {
		height: 80px;
	}
	.p3 .block {
		height: 60px;
	}
	.p1 .avatar {
		width: 68px;
		height: 68px;
	}

	.muted {
		margin: 0;
		color: var(--fg2);
	}

	@media (max-width: 760px) {
		.banner {
			grid-template-columns: 1fr;
		}
		.banner-art {
			height: 230px;
			order: -1;
		}
		.steps {
			grid-template-columns: 1fr;
			gap: 20px;
		}
	}
</style>

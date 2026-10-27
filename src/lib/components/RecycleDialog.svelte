<script>
	import { fade } from 'svelte/transition';
	import { formatCoins } from '#lib/coins.js';
	import { game, recycleDuplicates, recyclePreviewByRarity } from '#lib/game.svelte.js';

	// Recyclage des doublons au choix des raretés. Par défaut, seules les deux raretés les plus
	// basses sont cochées, pour qu'une carte rare ne parte pas sans qu'on l'ait voulu.

	/** @type {{ onclose: () => void, ondone: () => void }} */
	let { onclose, ondone } = $props();

	let rows = $state(/** @type {Map<string, { copies: number, coins: number }> | null} */ (null));
	let picked = $state(/** @type {Set<string>} */ (new Set()));
	let busy = $state(false);
	let error = $state('');
	let done = $state(/** @type {{ copies: number, coins: number } | null} */ (null));

	$effect(() => {
		recyclePreviewByRarity()
			.then((list) => {
				rows = new Map(list.map((r) => [r.rarity_id, r]));
				picked = new Set(
					game.rarities
						.slice(0, 2)
						.map((r) => r.id)
						.filter((id) => rows?.has(id))
				);
			})
			.catch(() => {
				error = 'Impossible de compter tes doublons. Réessaie dans un instant.';
				rows = new Map();
			});
	});

	const available = $derived(game.rarities.filter((r) => rows?.has(r.id)));
	const total = $derived(
		[...picked].reduce(
			(sum, id) => {
				const row = rows?.get(id);
				return row ? { copies: sum.copies + row.copies, coins: sum.coins + row.coins } : sum;
			},
			{ copies: 0, coins: 0 }
		)
	);
	/** Les deux plus hautes raretés cochées méritent un avertissement. */
	const precious = $derived(
		game.rarities.slice(-2).filter((r) => game.rarities.length > 2 && picked.has(r.id))
	);
	const allPicked = $derived(available.length > 0 && available.every((r) => picked.has(r.id)));

	/** @param {string} id */
	function toggle(id) {
		const next = new Set(picked);
		if (next.has(id)) next.delete(id);
		else next.add(id);
		picked = next;
	}

	function toggleAll() {
		picked = allPicked ? new Set() : new Set(available.map((r) => r.id));
	}

	async function recycle() {
		if (busy || !total.copies) return;
		busy = true;
		error = '';
		try {
			done = await recycleDuplicates(null, [...picked]);
			ondone();
		} catch (e) {
			error = `Recyclage impossible : ${/** @type {Error} */ (e).message}`;
		} finally {
			busy = false;
		}
	}

	function close() {
		if (!busy) onclose();
	}
</script>

<svelte:window onkeydown={(e) => e.key === 'Escape' && close()} />

<div
	class="overlay"
	transition:fade={{ duration: 160 }}
	onclick={(e) => e.target === e.currentTarget && close()}
	role="presentation"
>
	<div class="box" role="dialog" aria-modal="true" aria-labelledby="recyclage-titre">
		<header class="head">
			<span class="icon" aria-hidden="true">
				<svg viewBox="0 0 24 24">
					<path
						d="M4 12a8 8 0 0 1 13.7-5.6L20 8.5M20 4v4.5h-4.5M20 12a8 8 0 0 1-13.7 5.6L4 15.5M4 20v-4.5h4.5"
					/>
				</svg>
			</span>
			<div class="head-text">
				<p class="kicker mono">Hippo Coins</p>
				<h2 id="recyclage-titre">Recycler mes doublons</h2>
			</div>
			<button class="x" onclick={close} aria-label="Fermer" disabled={busy}>
				<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18" /></svg>
			</button>
		</header>

		{#if done}
			<div class="done" role="status">
				<p class="gain mono">+{formatCoins(done.coins)}</p>
				<p>{done.copies} doublon{done.copies > 1 ? 's' : ''} recyclé{done.copies > 1 ? 's' : ''}</p>
				<p class="muted">Solde : {formatCoins(game.profile?.hippo_coins)}</p>
			</div>
			<footer class="foot">
				<button class="btn wide" onclick={onclose}>Terminé</button>
			</footer>
		{:else}
			<div class="scroll">
				{#if rows === null}
					<p class="muted">Calcul de tes doublons...</p>
				{:else if !available.length && !error}
					<p class="muted">Aucun doublon à recycler pour l'instant.</p>
				{:else}
					<div class="sub">
						<p class="muted">
							Choisis les raretés. Tu gardes toujours un exemplaire de chaque carte.
						</p>
						<button class="all mono" onclick={toggleAll}>
							{allPicked ? 'Tout décocher' : 'Tout cocher'}
						</button>
					</div>
					<ul class="list">
						{#each game.rarities as r, i (r.id)}
							{@const row = rows.get(r.id)}
							<li style:--rc={r.color} style:--i={i}>
								<label class:on={picked.has(r.id)} class:empty={!row}>
									<input
										type="checkbox"
										checked={picked.has(r.id)}
										disabled={!row || busy}
										onchange={() => toggle(r.id)}
									/>
									<span class="box-check" aria-hidden="true">
										<svg viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5" /></svg>
									</span>
									<span class="gem" aria-hidden="true"></span>
									<span class="name">{r.name}</span>
									<span class="mono count">
										{row ? `x${row.copies} doublon${row.copies > 1 ? 's' : ''}` : 'aucun doublon'}
									</span>
									<span class="mono value">{row ? `+${formatCoins(row.coins)}` : ''}</span>
								</label>
							</li>
						{/each}
					</ul>
					{#if precious.length}
						<p class="warn" role="note">
							Attention : tu vas aussi recycler tes doublons {precious
								.map((r) => r.name)
								.join(' et ')}.
						</p>
					{/if}
				{/if}
				{#if error}<p class="error" role="alert">{error}</p>{/if}
			</div>

			<footer class="foot">
				<p class="sum">
					<span class="mono">{total.copies} doublon{total.copies > 1 ? 's' : ''}</span>
					<strong class="mono">+{formatCoins(total.coins)}</strong>
				</p>
				<button class="btn wide" onclick={recycle} disabled={busy || !total.copies}>
					{busy ? 'Recyclage...' : 'Recycler'}
				</button>
			</footer>
		{/if}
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
	.box {
		position: relative;
		display: grid;
		grid-template-rows: auto minmax(0, 1fr) auto;
		width: min(460px, 100%);
		max-height: min(680px, calc(100dvh - 32px));
		overflow: hidden;
		border-radius: 22px;
		background:
			radial-gradient(ellipse 90% 140px at 50% 0%, rgb(245 197 24 / 12%), transparent),
			linear-gradient(180deg, #17141c, var(--bg2) 220px);
		border: 1px solid rgb(255 255 255 / 8%);
		box-shadow:
			inset 0 1px 0 rgb(255 255 255 / 6%),
			0 40px 90px rgb(0 0 0 / 60%);
		animation: pop 0.32s cubic-bezier(0.2, 0.9, 0.3, 1.2);
	}

	.head {
		display: flex;
		align-items: center;
		gap: 14px;
		padding: 20px 20px 12px;
	}
	.icon {
		flex: none;
		display: grid;
		place-items: center;
		width: 44px;
		height: 44px;
		border-radius: 13px;
		background: linear-gradient(160deg, #ffe073, var(--gold) 55%, #c99600);
		color: #1b1400;
		box-shadow: 0 8px 22px rgb(245 197 24 / 28%);
	}
	.head-text {
		flex: 1;
		min-width: 0;
	}
	.kicker {
		margin: 0 0 2px;
		font-size: 0.68rem;
		text-transform: uppercase;
		letter-spacing: 0.16em;
		color: var(--gold);
	}
	h2 {
		margin: 0;
		font-family: var(--disp);
		font-size: 1.45rem;
		font-weight: 800;
		letter-spacing: -0.02em;
		line-height: 1.1;
	}
	.x {
		flex: none;
		display: grid;
		place-items: center;
		width: 36px;
		height: 36px;
		padding: 0;
		border: 1px solid var(--line2);
		border-radius: 50%;
		background: rgb(255 255 255 / 4%);
		color: var(--fg2);
		cursor: pointer;
	}
	.x:hover:not(:disabled) {
		background: rgb(255 255 255 / 9%);
		color: var(--fg);
	}
	svg {
		width: 18px;
		height: 18px;
		fill: none;
		stroke: currentColor;
		stroke-width: 2;
		stroke-linecap: round;
		stroke-linejoin: round;
	}

	.scroll {
		display: grid;
		align-content: start;
		gap: 12px;
		padding: 4px 20px 14px;
		overflow-y: auto;
	}
	.sub {
		display: flex;
		align-items: flex-start;
		justify-content: space-between;
		gap: 12px;
	}
	.sub p {
		margin: 0;
		font-size: 0.88rem;
		line-height: 1.45;
	}
	.all {
		flex: none;
		padding: 4px 10px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--fg2);
		font-size: 0.68rem;
		text-transform: uppercase;
		cursor: pointer;
	}
	.all:hover {
		color: var(--fg);
		border-color: var(--dim);
	}

	.list {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
		gap: 8px;
	}
	.list li {
		animation: rise 0.35s ease-out both;
		animation-delay: calc(var(--i) * 40ms);
	}
	label {
		position: relative;
		display: grid;
		grid-template-columns: auto auto 1fr auto;
		grid-template-areas: 'check gem name value' 'check gem count value';
		align-items: center;
		gap: 0 12px;
		padding: 11px 14px;
		border-radius: 14px;
		border: 1px solid var(--line);
		background: rgb(255 255 255 / 2%);
		cursor: pointer;
		transition:
			border-color 0.15s,
			background 0.15s;
	}
	label.on {
		border-color: color-mix(in srgb, var(--rc) 55%, transparent);
		background: color-mix(in srgb, var(--rc) 10%, transparent);
	}
	label.empty {
		cursor: default;
		opacity: 0.45;
	}
	label:not(.empty):hover {
		border-color: color-mix(in srgb, var(--rc) 40%, var(--line2));
	}
	input {
		position: absolute;
		opacity: 0;
		pointer-events: none;
	}
	.box-check {
		grid-area: check;
		display: grid;
		place-items: center;
		width: 22px;
		height: 22px;
		border-radius: 7px;
		border: 1.5px solid var(--line2);
		color: transparent;
		transition:
			background 0.15s,
			border-color 0.15s;
	}
	.box-check svg {
		width: 14px;
		height: 14px;
		stroke-width: 3;
	}
	label.on .box-check {
		background: var(--rc);
		border-color: var(--rc);
		color: #120d14;
	}
	input:focus-visible + .box-check {
		outline: 2px solid var(--fg);
		outline-offset: 2px;
	}
	.gem {
		grid-area: gem;
		width: 12px;
		height: 12px;
		border-radius: 3px;
		transform: rotate(45deg);
		background: var(--rc);
		box-shadow: 0 0 10px color-mix(in srgb, var(--rc) 70%, transparent);
	}
	.name {
		grid-area: name;
		font-weight: 750;
		color: var(--rc);
	}
	.count {
		grid-area: count;
		font-size: 0.72rem;
		color: var(--muted);
	}
	.value {
		grid-area: value;
		font-size: 0.82rem;
		font-weight: 700;
		color: var(--gold);
	}
	label:not(.on) .value {
		color: var(--muted);
	}

	.warn {
		margin: 0;
		padding: 10px 12px;
		border-radius: 12px;
		border: 1px solid rgb(255 143 163 / 35%);
		background: rgb(255 143 163 / 8%);
		color: #ffb3c1;
		font-size: 0.85rem;
	}

	.foot {
		display: grid;
		gap: 12px;
		padding: 14px 20px 20px;
		background: linear-gradient(180deg, transparent, rgb(0 0 0 / 18%));
		border-top: 1px solid rgb(255 255 255 / 5%);
	}
	.sum {
		margin: 0;
		display: flex;
		align-items: baseline;
		justify-content: space-between;
		color: var(--muted);
		font-size: 0.82rem;
	}
	.sum strong {
		color: var(--gold);
		font-size: 1.1rem;
	}
	.wide {
		width: 100%;
	}

	.done {
		display: grid;
		justify-items: center;
		gap: 6px;
		padding: 18px 20px 24px;
		text-align: center;
	}
	.done p {
		margin: 0;
	}
	.gain {
		font-size: 2.2rem;
		font-weight: 800;
		color: var(--gold);
		text-shadow: 0 0 28px rgb(245 197 24 / 45%);
		animation: pop 0.45s cubic-bezier(0.2, 0.9, 0.3, 1.4);
	}

	.muted {
		color: var(--muted);
	}
	.error {
		margin: 0;
		color: #ff8fa3;
	}

	@keyframes pop {
		from {
			opacity: 0;
			transform: translateY(12px) scale(0.95);
		}
	}
	@keyframes rise {
		from {
			opacity: 0;
			transform: translateY(8px);
		}
	}

	/* Téléphone : la fenêtre monte du bas de l'écran. */
	@media (max-width: 560px) {
		.overlay {
			place-items: end center;
			padding: 0;
		}
		.box {
			width: 100%;
			max-height: 88dvh;
			border-radius: 22px 22px 0 0;
			animation-name: sheet;
		}
		.head {
			padding: 18px 16px 10px;
		}
		.scroll {
			padding: 4px 16px 12px;
		}
		.foot {
			padding: 12px 16px calc(16px + env(safe-area-inset-bottom));
		}
	}
	@keyframes sheet {
		from {
			transform: translateY(100%);
		}
	}

	@media (prefers-reduced-motion: reduce) {
		.box,
		.list li,
		.gain {
			animation: none;
		}
	}
</style>

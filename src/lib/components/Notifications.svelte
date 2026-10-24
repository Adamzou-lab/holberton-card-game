<script>
	import { fade } from 'svelte/transition';
	import { game, readNotifications } from '#lib/game.svelte.js';

	// Notifications privées : une carte glisse à l'écran du seul destinataire, à son arrivée ou en
	// direct. Elle reste jusqu'à ce qu'il la ferme ; une ouverture de booster en cours la fait patienter.

	const shown = $derived(game.opening ? [] : game.notifications.slice(0, 3));
</script>

{#if shown.length}
	<div class="stack" aria-live="polite">
		{#each shown as n, i (n.id)}
			<article class="toast" style:--i={i} out:fade={{ duration: 160 }}>
				<span class="icon" aria-hidden="true">
					<svg viewBox="0 0 24 24">
						<path d="M6 16V11a6 6 0 1 1 12 0v5l1.5 2h-15zM10 20.5a2 2 0 0 0 4 0" />
					</svg>
				</span>
				<div class="text">
					<p class="kicker mono">Rien que pour toi</p>
					<h3>{n.title}</h3>
					{#if n.body}<p class="body">{n.body}</p>{/if}
				</div>
				<button class="ok" onclick={() => readNotifications([n.id])}>OK</button>
			</article>
		{/each}
	</div>
{/if}

<style>
	.stack {
		position: fixed;
		right: 20px;
		bottom: 20px;
		z-index: 58;
		display: grid;
		gap: 10px;
		width: min(380px, calc(100vw - 32px));
	}
	.toast {
		position: relative;
		display: grid;
		grid-template-columns: auto 1fr;
		gap: 4px 14px;
		padding: 16px 16px 14px;
		border-radius: 18px;
		background:
			radial-gradient(circle at 0% 0%, rgb(245 197 24 / 16%), transparent 55%),
			linear-gradient(180deg, #1b1720, var(--bg2));
		border: 1px solid rgb(245 197 24 / 40%);
		box-shadow:
			inset 0 1px 0 rgb(255 230 140 / 10%),
			0 24px 60px rgb(0 0 0 / 55%),
			0 0 40px rgb(245 197 24 / 12%);
		animation: slide 0.55s cubic-bezier(0.2, 0.9, 0.3, 1.15) both;
		animation-delay: calc(var(--i) * 90ms);
	}
	.icon {
		position: relative;
		display: grid;
		place-items: center;
		width: 40px;
		height: 40px;
		border-radius: 12px;
		background: linear-gradient(160deg, #ffe073, var(--gold) 55%, #c99600);
		color: #1b1400;
		box-shadow: 0 8px 20px rgb(245 197 24 / 30%);
	}
	/* Onde qui part de l'icône à l'arrivée de la notification. */
	.icon::after {
		content: '';
		position: absolute;
		inset: 0;
		border-radius: inherit;
		border: 2px solid var(--gold);
		animation: ping 1.6s ease-out 0.4s 2;
		opacity: 0;
	}
	.icon svg {
		width: 20px;
		height: 20px;
		fill: none;
		stroke: currentColor;
		stroke-width: 2;
		stroke-linecap: round;
		stroke-linejoin: round;
	}
	.text {
		display: grid;
		gap: 4px;
		min-width: 0;
	}
	.kicker {
		margin: 0;
		font-size: 0.66rem;
		text-transform: uppercase;
		letter-spacing: 0.14em;
		color: var(--gold);
	}
	h3 {
		margin: 0;
		font-size: 1.02rem;
		font-weight: 750;
		line-height: 1.25;
		overflow-wrap: anywhere;
	}
	.body {
		margin: 0;
		color: var(--fg2);
		font-size: 0.9rem;
		line-height: 1.5;
		white-space: pre-line;
		overflow-wrap: anywhere;
	}
	.ok {
		grid-column: 2;
		justify-self: end;
		margin-top: 8px;
		padding: 8px 18px;
		border: 0;
		border-radius: var(--r-pill);
		background: linear-gradient(180deg, #ffe073, var(--gold) 60%, #d9a800);
		color: #1b1400;
		font: inherit;
		font-size: 0.85rem;
		font-weight: 750;
		cursor: pointer;
		box-shadow: inset 0 1px 0 rgb(255 255 255 / 45%);
		transition: transform 0.15s;
	}
	.ok:hover {
		transform: translateY(-1px);
	}

	@keyframes slide {
		from {
			opacity: 0;
			transform: translateX(40px) scale(0.96);
		}
	}
	@keyframes ping {
		from {
			opacity: 0.9;
			transform: scale(1);
		}
		to {
			opacity: 0;
			transform: scale(1.6);
		}
	}

	/* Téléphone : la carte descend du haut de l'écran. */
	@media (max-width: 560px) {
		.stack {
			top: calc(12px + env(safe-area-inset-top));
			right: 16px;
			bottom: auto;
			left: 16px;
			width: auto;
		}
		.toast {
			animation-name: drop;
		}
	}
	@keyframes drop {
		from {
			opacity: 0;
			transform: translateY(-24px);
		}
	}

	@media (prefers-reduced-motion: reduce) {
		.toast,
		.icon::after {
			animation: none;
		}
	}
</style>

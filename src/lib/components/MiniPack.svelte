<script>
	/**
	 * Petit booster décoratif (vitrine de l'accueil) : satin de la couleur du booster, logo
	 * Holberton, médaillon hippocampe doré et reflet qui passe régulièrement.
	 * @type {{ color: string, name: string, count?: number, secret?: boolean }}
	 */
	let { color, name, count = 3, secret = false } = $props();
</script>

<div class="mp" style:--pk={color} aria-hidden="true">
	<div class="cap">
		<span class="brand"><span class="mark"><span class="seahorse"></span></span>Holberton</span>
	</div>
	<div class="tear"></div>
	<div class="body">
		<div class="medal">
			{#if secret}
				<span class="secret">?</span>
			{:else}
				<span class="seahorse foil"></span>
			{/if}
		</div>
		<div class="title">{name}</div>
		<div class="count">{count} cartes</div>
	</div>
	<div class="crimp top"></div>
	<div class="crimp bottom"></div>
	<div class="sheen"></div>
</div>

<style>
	.mp {
		position: relative;
		container-type: inline-size;
		width: 100%;
		aspect-ratio: 5 / 8;
		overflow: hidden;
		border-radius: 6% / 4%;
		background:
			repeating-linear-gradient(45deg, rgb(255 255 255 / 3%) 0 1px, transparent 1px 3px),
			linear-gradient(100deg, transparent 18%, rgb(255 255 255 / 16%) 32%, transparent 46%),
			linear-gradient(
				165deg,
				color-mix(in srgb, var(--pk) 62%, #fff) 0%,
				var(--pk) 34%,
				color-mix(in srgb, var(--pk) 78%, #000) 66%,
				color-mix(in srgb, var(--pk) 48%, #000) 100%
			);
		box-shadow:
			inset 0 0 26px color-mix(in srgb, color-mix(in srgb, var(--pk) 30%, #000) 50%, transparent),
			0 14px 30px rgb(0 0 0 / 45%);
	}
	.cap {
		position: absolute;
		inset: 0 0 auto;
		height: 17%;
		display: grid;
		place-items: center;
		background: linear-gradient(180deg, rgb(0 0 0 / 22%), transparent);
	}
	.brand {
		display: flex;
		align-items: center;
		gap: 4cqw;
		font-family: var(--mono, monospace);
		font-weight: 700;
		font-size: 6cqw;
		letter-spacing: 0.18em;
		text-transform: uppercase;
		color: rgb(255 238 214 / 92%);
	}
	.mark {
		width: 9cqw;
		height: 9cqw;
		display: grid;
		place-items: center;
		border-radius: 2cqw;
		background: rgb(255 238 214 / 92%);
		color: color-mix(in srgb, var(--pk) 78%, #000);
	}
	.mark .seahorse {
		height: 70%;
	}
	.tear {
		position: absolute;
		top: 19%;
		left: 7%;
		right: 7%;
		border-top: 1px dashed rgb(255 238 214 / 45%);
	}
	.body {
		position: absolute;
		inset: 24% 0 8%;
		display: grid;
		justify-items: center;
		align-content: center;
		gap: 4cqw;
	}
	.medal {
		position: relative;
		width: 52cqw;
		height: 52cqw;
		display: grid;
		place-items: center;
		border-radius: 50%;
		background: radial-gradient(circle at 40% 35%, #2a2733, #15141a 70%);
		box-shadow:
			0 0 0 1.4cqw #f5c518,
			0 0 0 2.8cqw color-mix(in srgb, var(--pk) 58%, #000),
			0 6cqw 12cqw color-mix(in srgb, color-mix(in srgb, var(--pk) 30%, #000) 55%, transparent),
			inset 0 0 8cqw rgb(0 0 0 / 60%);
	}
	.foil {
		height: 72%;
		background: linear-gradient(160deg, #fff4c2, #f5c518 35%, #b8860b 62%, #ffe27a 88%);
		filter: drop-shadow(0 1cqw 2cqw rgb(0 0 0 / 50%));
	}
	.secret {
		background: linear-gradient(160deg, #fff4c2, #f5c518 35%, #b8860b 62%, #ffe27a 88%);
		-webkit-background-clip: text;
		background-clip: text;
		-webkit-text-fill-color: transparent;
		font-family: var(--disp, sans-serif);
		font-weight: 800;
		font-size: 26cqw;
		filter: drop-shadow(0 1cqw 2cqw rgb(0 0 0 / 50%));
	}
	.title {
		max-width: 88%;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
		font-family: var(--disp, sans-serif);
		font-weight: 800;
		font-size: 11cqw;
		color: #fff4e6;
		text-shadow: 0 1cqw 5cqw
			color-mix(in srgb, color-mix(in srgb, var(--pk) 30%, #000) 60%, transparent);
	}
	.count {
		padding: 1.2cqw 4cqw;
		border-radius: 999px;
		background: rgb(14 13 18 / 70%);
		font-family: var(--mono, monospace);
		font-size: 5cqw;
		color: #fff4e6;
	}
	.crimp {
		position: absolute;
		left: 0;
		right: 0;
		height: 3.5%;
		background:
			repeating-linear-gradient(90deg, rgb(0 0 0 / 22%) 0 2px, rgb(255 255 255 / 16%) 2px 4px),
			linear-gradient(180deg, rgb(255 255 255 / 10%), transparent);
	}
	.crimp.top {
		top: 0;
	}
	.crimp.bottom {
		bottom: 0;
	}
	/* Reflet doré qui balaie le paquet de temps en temps. */
	.sheen {
		position: absolute;
		inset: -20% -60%;
		background: linear-gradient(
			105deg,
			transparent 42%,
			rgb(255 255 255 / 28%) 50%,
			transparent 58%
		);
		transform: translateX(-70%);
		animation: sheen 4.5s ease-in-out infinite;
		animation-delay: var(--sheen-delay, 0s);
		pointer-events: none;
	}
	@keyframes sheen {
		0%,
		55% {
			transform: translateX(-70%);
		}
		85%,
		100% {
			transform: translateX(70%);
		}
	}
	@media (prefers-reduced-motion: reduce) {
		.sheen {
			animation: none;
			opacity: 0;
		}
	}
</style>

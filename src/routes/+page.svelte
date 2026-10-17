<script>
	import { useServerClock } from '#lib/clock.svelte.js';
	import { formatCountdown } from '#lib/format.js';
	import { game, signInDev, signInWithDiscord } from '#lib/game.svelte.js';

	const dev = import.meta.env.DEV;
	const clock = useServerClock();

	let email = $state('joueur.a@test.local');
	let password = $state('');
	let error = $state('');

	const remaining = $derived(game.nextBoosterAt - clock.now);

	async function discord() {
		error = '';
		const { error: e } = await signInWithDiscord();
		if (e) error = `Connexion Discord impossible : ${e.message}`;
	}

	async function devLogin(/** @type {SubmitEvent} */ event) {
		event.preventDefault();
		error = '';
		const { error: e } = await signInDev(email, password);
		if (e) error = e.message;
	}
</script>

<svelte:head>
	<title>Holberton's Card Game</title>
</svelte:head>

{#if !game.session}
	<section class="hero">
		<div class="logo"><span class="seahorse"></span></div>
		<p class="kicker mono">Holberton School · jeu de cartes</p>
		<h1>Holberton's <span>Card Game</span></h1>
		<p>
			Ouvre des boosters, complète ta collection et échange tes cartes avec les autres étudiants.
		</p>
		<button class="btn discord" onclick={discord}>Se connecter avec Discord</button>
		{#if error}<p class="error" role="alert">{error}</p>{/if}

		{#if dev}
			<form class="dev" onsubmit={devLogin}>
				<p>Connexion de test (visible seulement en développement)</p>
				<input type="email" bind:value={email} aria-label="Adresse du compte de test" />
				<input
					type="password"
					bind:value={password}
					placeholder="Mot de passe (voir supabase/seed.sql)"
					aria-label="Mot de passe du compte de test"
				/>
				<button class="btn ghost" type="submit">Connexion de test</button>
			</form>
		{/if}
	</section>
{:else}
	<section class="home">
		<h1>Salut {game.profile?.username}</h1>
		<div class="status">
			{#if remaining > 0}
				<p class="label mono">Prochain booster</p>
				<p class="timer mono">{formatCountdown(remaining)}</p>
				<a class="btn ghost" href="/booster">Voir le booster</a>
			{:else}
				<p class="label mono">Booster disponible</p>
				<p class="timer mono ready">prêt</p>
				<a class="btn" href="/booster">Ouvrir un booster</a>
			{/if}
		</div>
		<a class="link" href="/collection">Voir ma collection</a>
	</section>
{/if}

<style>
	.hero,
	.home {
		display: grid;
		justify-items: center;
		text-align: center;
		gap: 16px;
		padding-top: 6vh;
	}
	.logo {
		width: 88px;
		height: 88px;
		display: grid;
		place-items: center;
		border-radius: 22px;
		background: var(--acc);
		color: #fff;
		transform: rotate(-4deg);
		box-shadow:
			0 0 0 5px var(--bg),
			0 0 0 7px var(--gold),
			0 0 60px rgb(225 0 60 / 45%);
	}
	.logo .seahorse {
		height: 62px;
	}
	.kicker {
		font-size: 0.75rem;
		text-transform: uppercase;
		letter-spacing: 0.12em;
		color: var(--teal);
	}
	h1 span {
		color: var(--acc2);
	}
	h1 {
		margin: 0;
		font-size: clamp(2rem, 6vw, 3.2rem);
		letter-spacing: -0.02em;
	}
	p {
		margin: 0;
		color: var(--muted);
		max-width: 46ch;
	}
	.discord {
		background: #5865f2;
		box-shadow: 0 8px 22px rgb(88 101 242 / 35%);
	}
	.error {
		color: #ff8fa3;
	}
	.dev {
		display: grid;
		gap: 8px;
		margin-top: 32px;
		padding: 16px;
		width: min(360px, 100%);
		border: 1px dashed var(--line);
		border-radius: 12px;
	}
	.dev p {
		font-size: 0.8rem;
	}
	.dev input {
		padding: 10px 12px;
		border-radius: 8px;
		border: 1px solid var(--line);
		background: var(--panel);
		color: var(--fg);
		font: inherit;
	}
	.status {
		display: grid;
		justify-items: center;
		gap: 14px;
		padding: 24px 32px;
		border-radius: 16px;
		background: var(--panel);
		border: 1px solid var(--line2);
		border-radius: var(--r-xl);
		min-width: min(320px, 100%);
	}
	.label {
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.1em;
		color: var(--mut);
	}
	.timer {
		font-size: 1.8rem;
		font-weight: 700;
		color: var(--fg);
	}
	.timer.ready {
		color: var(--gold);
	}
	.btn {
		text-decoration: none;
	}
	.link {
		color: var(--muted);
	}
</style>

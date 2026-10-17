<script>
	import { goto } from '$app/navigation';
	import { game } from '#lib/game.svelte.js';

	// supabase-js échange automatiquement le code reçu de Discord contre une session.
	const providerError = new URLSearchParams(location.search).get('error_description');
	let slow = $state(false);

	$effect(() => {
		if (game.session) goto('/', { replaceState: true });
	});

	$effect(() => {
		const timer = setTimeout(() => (slow = true), 8000);
		return () => clearTimeout(timer);
	});
</script>

<section>
	{#if providerError}
		<p>La connexion a échoué : {providerError}</p>
		<a class="btn" href="/">Revenir à l'accueil</a>
	{:else if slow}
		<p>La connexion prend plus de temps que prévu.</p>
		<a class="btn" href="/">Revenir à l'accueil</a>
	{:else}
		<p>Connexion en cours...</p>
	{/if}
</section>

<style>
	section {
		display: grid;
		justify-items: center;
		gap: 16px;
		padding-top: 12vh;
		color: var(--muted);
	}
	.btn {
		text-decoration: none;
	}
</style>

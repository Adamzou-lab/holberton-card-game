import { serverNow } from './game.svelte.js';

/** Heure du serveur, mise à jour chaque seconde. À appeler pendant l'initialisation d'un composant. */
export function useServerClock() {
	let now = $state(serverNow());
	$effect(() => {
		const timer = setInterval(() => (now = serverNow()), 1000);
		return () => clearInterval(timer);
	});
	return {
		get now() {
			return now;
		}
	};
}

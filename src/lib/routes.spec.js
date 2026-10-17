import { readFileSync, readdirSync } from 'node:fs';
import { join, relative, sep } from 'node:path';
import { describe, expect, it } from 'vitest';

// Cloudflare Pages ne sert l'application que pour les routes listées dans static/_redirects.
// Ce test échoue si une page est ajoutée sans sa règle (sinon : 404 en production).

const ROUTES_DIR = join(process.cwd(), 'src', 'routes');

/** @param {string} dir @returns {string[]} */
function pageRoutes(dir) {
	const routes = [];
	for (const entry of readdirSync(dir, { withFileTypes: true })) {
		const full = join(dir, entry.name);
		if (entry.isDirectory()) routes.push(...pageRoutes(full));
		else if (entry.name === '+page.svelte') {
			// Les segments à paramètre ([id]) deviennent un joker pour Cloudflare (/joueur/*).
			const rel = relative(ROUTES_DIR, dir)
				.split(sep)
				.map((seg) => (seg.startsWith('[') ? '*' : seg))
				.join('/');
			routes.push(rel ? `/${rel}` : '/');
		}
	}
	return routes;
}

describe('règles Cloudflare Pages', () => {
	const redirects = readFileSync(join(process.cwd(), 'static', '_redirects'), 'utf8');
	const headers = readFileSync(join(process.cwd(), 'static', '_headers'), 'utf8');

	for (const route of pageRoutes(ROUTES_DIR)) {
		it(`la page ${route} est servie et jamais mise en cache`, () => {
			const r = route.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
			expect(redirects).toMatch(new RegExp(`^${r} /200 200$`, 'm'));
			expect(headers).toMatch(new RegExp(`^${r}\\n\\s+Cache-Control: no-store`, 'm'));
		});
	}
});

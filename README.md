# Holberton's Card Game

Jeu de cartes à collectionner pour l'école : ouverture de boosters, collection, effets de cartes,
et bientôt échanges entre joueurs. Connexion par Discord.

- **Front** : SvelteKit 3 (Svelte 5), construit en site statique (`build/`).
- **Back** : Supabase (Auth Discord, Postgres, Storage).
- **Principe** : le serveur décide. Le tirage des cartes, le délai entre deux boosters et les échanges
  sont des fonctions SQL ; le navigateur n'a qu'un accès en lecture, limité par les règles RLS.

## Démarrer en local

Prérequis : Node 24, Docker Desktop lancé, Supabase CLI (`brew install supabase/tap/supabase`).

```bash
npm install --ignore-scripts
supabase start -x vector,logflare,edge-runtime,imgproxy
supabase db reset        # applique les migrations et le seed de test
cp .env.example .env     # puis renseigner la clé : supabase status
npm run dev              # http://localhost:5173
```

En développement, un formulaire « Connexion de test » apparaît sur l'accueil. Les comptes et leur
mot de passe sont dans `supabase/seed.sql` (admin, joueur A, joueur B). Ce formulaire n'existe pas
dans la version de production.

Le tableau de bord Supabase local (Studio) est sur http://127.0.0.1:54323.

## Créer les raretés et les cartes

En attendant une page d'administration, tout se fait dans Studio :

1. **Raretés** : table `rarities`. `drop_weight` est un poids relatif (60 sort 30 fois plus souvent
   que 2), `sort_order` va de la plus basse à la plus haute, `color` colore la carte et ses effets.
   Les effets holographiques augmentent avec le rang ; la rareté la plus haute a des paillettes.
2. **Images** : Storage, bucket `card-images` (privé, lisible par les joueurs connectés).
3. **Cartes** : table `cards`, avec `image_path` = chemin du fichier dans le bucket.
   Pour retirer une carte du tirage sans la supprimer des collections : `is_active = false`.
4. **Réglages** : table `game_settings` (cartes par booster, délai entre deux boosters, taille max
   d'un échange).

Pour se donner les droits admin : `profiles.is_admin = true` sur son compte.

## Activer la connexion Discord

1. Sur https://discord.com/developers/applications : nouvelle application, onglet OAuth2.
2. Ajouter la redirection : `http://127.0.0.1:54321/auth/v1/callback` (en local).
3. Créer `supabase/.env` (ignoré par git) :
   ```
   SUPABASE_AUTH_EXTERNAL_DISCORD_CLIENT_ID=...
   SUPABASE_AUTH_EXTERNAL_DISCORD_SECRET=...
   ```
4. Dans `supabase/config.toml`, section `[auth.external.discord]` : `enabled = true`.
5. `supabase stop && supabase start -x vector,logflare,edge-runtime,imgproxy`.

Seules les inscriptions venant de Discord sont acceptées : la base refuse les autres
(migration `discord_only_signup`).

## Tests

```bash
supabase test db     # 20 tests SQL : sécurité, délai, échanges, répartition des raretés
npm test             # tests unitaires
npm run check        # vérification des types (JSDoc)
```

## Mise en production

Le site utilise **Cloudflare Pages**, projet `cardgame`, domaine https://cardgame.adamzou.fr.
Le projet Supabase hébergé est `holberton-card-game`, région Paris (`eu-west-3`),
référence `flbzmxgnkmvweakwnsks`.

1. Dans un terminal connecté à Supabase :
   ```bash
   supabase link --project-ref flbzmxgnkmvweakwnsks
   supabase db push --dry-run --skip-vault
   supabase db push --skip-vault
   supabase migration list
   ```
   **Ne jamais envoyer `supabase/seed.sql` ni ajouter `--include-seed` en production.**
2. Dans Supabase Auth : Email désactivé, Discord activé ; Site URL
   `https://cardgame.adamzou.fr` et Redirect URL `https://cardgame.adamzou.fr/auth/callback`.
   Dans Discord OAuth2 : callback `https://flbzmxgnkmvweakwnsks.supabase.co/auth/v1/callback`,
   Public Client désactivé. Adam saisit lui-même le Client Secret dans le tableau de bord.
3. Créer `.env.production` (ignoré par Git) avec seulement :
   ```dotenv
   VITE_SUPABASE_URL=https://flbzmxgnkmvweakwnsks.supabase.co
   VITE_SUPABASE_PUBLISHABLE_KEY=<clé publique publishable du projet>
   ```
   Aucune clé secrète/service-role ni mot de passe dans le frontend.
4. Lancer les tests ci-dessus, puis `npm run build`. Archiver le **contenu** de `build/`
   et le transférer dans Cloudflare Pages → `cardgame` → Create deployment → Production.
   Les fichiers `static/_redirects` et `static/_headers` sont copiés dans le build :
   routes applicatives vers `200.html`, cache long pour les fichiers immuables et aucun cache HTML.
   La cible des règles est `/200`, car Cloudflare normalise `/200.html` en `/200`.
5. Vérifier `/`, `/collection`, `/booster`, `/auth/callback`, les en-têtes de cache,
   la console et la connexion Discord réelle. Confirmer la création du profil avant de
   lui donner les droits administrateur, avec l'accord d'Adam.

Le formulaire « Connexion de test » et l'URL d'API locale doivent être absents du build.
Le SDK Supabase peut conserver des chaînes internes `localhost`/`127.0.0.1` inutilisées :
contrôler l'URL configurée et les requêtes réelles, sans modifier le code du SDK pour masquer ces chaînes.

## Crédits

- Mise en scène de l'ouverture inspirée de kyara.games (analyse du code client public, aucun code
  ni visuel repris).
- Effets holographiques inspirés des techniques de pokemon-cards-css (simeydotme), code réécrit.
- Hippocampe : logo de Holberton School (`static/brand/hippocampe.avif`, récupéré sur
  holbertonschool.fr). Son usage doit être validé par l'école.

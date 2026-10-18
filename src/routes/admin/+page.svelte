<script>
	import { fade, scale } from 'svelte/transition';
	import Card from '#lib/components/Card.svelte';
	import PhotoCropper from '#lib/components/PhotoCropper.svelte';
	import {
		activateCards,
		deleteCard,
		deleteRarity,
		loadAdminData,
		saveCard,
		saveRarities,
		saveSettings
	} from '#lib/admin-api.js';
	import { dropChances, intervalToHours, nameFromFilename, slugify } from '#lib/admin.js';
	import { game, refreshBoosterStatus, withImageUrls } from '#lib/game.svelte.js';
	import { autoCropFile } from '#lib/photo.js';

	/** @typedef {import('#lib/admin-api.js').CardRow} CardRow */
	/** @typedef {{ id: string, name: string, color: string, drop_weight: number, sort_order: number }} RarityRow */

	let tab = $state(/** @type {'cards' | 'rarities' | 'settings'} */ ('cards'));
	let loading = $state(true);
	let error = $state('');
	let notice = $state('');

	let cards = $state(/** @type {(CardRow & { id: string })[]} */ ([]));
	let copies = $state(/** @type {Map<string, number>} */ (new Map()));
	let urls = $state(/** @type {Map<string, string>} */ (new Map()));
	let rarityRows = $state(/** @type {RarityRow[]} */ ([]));
	let form = $state({
		booster_size: 3,
		cooldown_hours: 5,
		max_trade_items: 10,
		stat_labels: ['POW', 'AURA'],
		pity_threshold: 100
	});

	let search = $state('');
	let filter = $state('all');

	let editing = $state(/** @type {CardRow | null} */ (null));
	let photoSrc = $state(/** @type {string | null} */ (null));
	let photoPreview = $state(/** @type {string | null} */ (null));
	let cropper = $state(/** @type {{ exportBlob: () => Promise<Blob> } | undefined} */ (undefined));
	let showBack = $state(false);
	let saving = $state(false);
	let formError = $state('');

	let importing = $state(
		/** @type {{ done: number, total: number, errors: string[] } | null} */ (null)
	);
	let newRarity = $state({ name: '', color: '#4d9bff', drop_weight: 10 });

	const isAdmin = $derived(game.profile?.is_admin === true);

	async function load() {
		error = '';
		try {
			const data = await loadAdminData();
			cards = data.cards;
			copies = data.copies;
			rarityRows = data.rarities.map((/** @type {RarityRow} */ r) => ({ ...r }));
			form = {
				booster_size: data.settings.booster_size,
				cooldown_hours: intervalToHours(data.settings.booster_cooldown),
				max_trade_items: data.settings.max_trade_items,
				stat_labels: [...data.settings.stat_labels],
				pity_threshold: data.settings.pity_threshold
			};
			await refreshUrls(data.cards);
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		} finally {
			loading = false;
		}
	}

	/** @param {CardRow[]} list */
	async function refreshUrls(list) {
		const signed = await withImageUrls(list.filter((c) => c.image_path));
		const next = new Map(urls);
		for (const c of signed) if (c.image_path && c.image_url) next.set(c.image_path, c.image_url);
		urls = next;
	}

	$effect(() => {
		if (isAdmin) load();
	});

	// ---------- Cartes ----------
	const activeCounts = $derived.by(() => {
		const m = new Map();
		for (const c of cards) if (c.is_active) m.set(c.rarity_id, (m.get(c.rarity_id) ?? 0) + 1);
		return m;
	});
	const totalCounts = $derived.by(() => {
		const m = new Map();
		for (const c of cards) m.set(c.rarity_id, (m.get(c.rarity_id) ?? 0) + 1);
		return m;
	});
	const chances = $derived(dropChances(rarityRows, activeCounts));
	const drafts = $derived(cards.filter((c) => !c.is_active));
	const shown = $derived.by(() => {
		const q = search.trim().toLocaleLowerCase('fr');
		return cards.filter((c) => {
			if (filter === 'active' && !c.is_active) return false;
			if (filter === 'drafts' && c.is_active) return false;
			if (filter.startsWith('r:') && c.rarity_id !== filter.slice(2)) return false;
			return !q || `${c.name} ${c.subtitle ?? ''}`.toLocaleLowerCase('fr').includes(q);
		});
	});

	const previewCard = $derived(
		editing && {
			...editing,
			image_url: photoPreview ?? (photoSrc ? null : urls.get(editing.image_path ?? ''))
		}
	);

	function resetPhoto() {
		if (photoSrc) URL.revokeObjectURL(photoSrc);
		photoSrc = null;
		photoPreview = null;
		showBack = false;
		formError = '';
	}

	/** @param {string} [rarityId] */
	function newCard(rarityId) {
		resetPhoto();
		editing = {
			name: '',
			subtitle: '',
			description: '',
			rarity_id: rarityId ?? rarityRows[0]?.id ?? '',
			image_path: null,
			is_active: true,
			stat_1: null,
			stat_2: null
		};
	}

	/** @param {CardRow} card */
	function edit(card) {
		resetPhoto();
		editing = { ...card };
	}

	function close() {
		resetPhoto();
		editing = null;
	}

	function pickPhoto(/** @type {Event} */ e) {
		const input = /** @type {HTMLInputElement} */ (e.currentTarget);
		const file = input.files?.[0];
		input.value = '';
		if (!file || !editing) return;
		if (photoSrc) URL.revokeObjectURL(photoSrc);
		photoSrc = URL.createObjectURL(file);
		photoPreview = null;
		if (!editing.name.trim()) editing.name = nameFromFilename(file.name);
	}

	/** Stats tirées au hasard, plus hautes pour les raretés élevées. */
	function randomStats() {
		if (!editing) return;
		const level = Math.max(
			0,
			rarityRows.findIndex((r) => r.id === editing?.rarity_id)
		);
		const roll = () =>
			Math.min(99, Math.max(1, Math.round(25 + level * 17 + (Math.random() - 0.4) * 34)));
		editing.stat_1 = roll();
		editing.stat_2 = roll();
	}

	/** @param {number | null | undefined} v */
	const validStat = (v) => v == null || (Number.isInteger(v) && v >= 0 && v <= 99);

	/** @param {boolean} another */
	async function save(another) {
		if (!editing) return;
		if (!editing.name.trim()) return (formError = 'Le nom est obligatoire.');
		if (!editing.rarity_id) return (formError = 'Choisis une rareté.');
		if (!validStat(editing.stat_1) || !validStat(editing.stat_2)) {
			return (formError = 'Les stats vont de 0 à 99.');
		}
		saving = true;
		formError = '';
		const keepRarity = editing.rarity_id;
		try {
			const photo = photoSrc && cropper ? await cropper.exportBlob() : null;
			const saved = await saveCard(editing, photo);
			const idx = cards.findIndex((c) => c.id === saved.id);
			if (idx >= 0) cards[idx] = saved;
			else cards = [saved, ...cards];
			await refreshUrls([saved]);
			notice = `« ${saved.name} » enregistrée.`;
			if (another) newCard(keepRarity);
			else close();
		} catch (e) {
			formError = /** @type {Error} */ (e).message;
		} finally {
			saving = false;
		}
	}

	async function remove() {
		if (!editing?.id) return;
		const card = /** @type {CardRow & { id: string }} */ (editing);
		if (!confirm(`Supprimer définitivement « ${card.name} » et sa photo ?`)) return;
		saving = true;
		try {
			await deleteCard(card);
			cards = cards.filter((c) => c.id !== card.id);
			notice = `« ${card.name} » supprimée.`;
			close();
		} catch (e) {
			formError = /** @type {Error} */ (e).message;
		} finally {
			saving = false;
		}
	}

	async function bulkImport(/** @type {Event} */ e) {
		const input = /** @type {HTMLInputElement} */ (e.currentTarget);
		const files = [...(input.files ?? [])];
		input.value = '';
		if (!files.length) return;
		const rarity = rarityRows[0]?.id;
		if (!rarity) return (error = "Crée d'abord au moins une rareté.");
		importing = { done: 0, total: files.length, errors: [] };
		const created = [];
		for (const file of files) {
			try {
				const photo = await autoCropFile(file);
				const saved = await saveCard(
					{
						name: nameFromFilename(file.name) || 'Sans nom',
						subtitle: null,
						description: null,
						rarity_id: rarity,
						image_path: null,
						is_active: false,
						stat_1: null,
						stat_2: null
					},
					photo
				);
				created.push(saved);
				cards = [saved, ...cards];
			} catch (err) {
				importing.errors.push(`${file.name} : ${/** @type {Error} */ (err).message}`);
			}
			importing.done += 1;
		}
		await refreshUrls(created);
		notice = `${created.length} brouillon(s) créé(s). Vérifie chaque carte, puis mets-les en jeu.`;
	}

	async function activateDrafts() {
		if (
			!confirm(`Mettre en jeu ${drafts.length} carte(s) ? Elles pourront sortir dans les boosters.`)
		) {
			return;
		}
		try {
			await activateCards(drafts.map((c) => /** @type {string} */ (c.id)));
			cards = cards.map((c) => ({ ...c, is_active: true }));
			notice = 'Brouillons mis en jeu.';
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	// ---------- Raretés ----------
	/** @param {number} i @param {number} dir */
	function moveRarity(i, dir) {
		const j = i + dir;
		if (j < 0 || j >= rarityRows.length) return;
		const rows = [...rarityRows];
		[rows[i], rows[j]] = [rows[j], rows[i]];
		rarityRows = rows;
	}

	async function persistRarities() {
		error = '';
		try {
			await saveRarities(
				rarityRows.map((r, i) => ({ ...r, drop_weight: Number(r.drop_weight), sort_order: i + 1 }))
			);
			notice = 'Raretés enregistrées.';
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	async function addRarity() {
		const id = slugify(newRarity.name);
		if (!id) return (error = 'Donne un nom à la rareté.');
		if (rarityRows.some((r) => r.id === id)) return (error = 'Cette rareté existe déjà.');
		if (!(Number(newRarity.drop_weight) > 0)) return (error = 'Le poids doit être supérieur à 0.');
		rarityRows = [
			...rarityRows,
			{
				id,
				name: newRarity.name.trim(),
				color: newRarity.color,
				drop_weight: Number(newRarity.drop_weight),
				sort_order: rarityRows.length + 1
			}
		];
		await persistRarities();
		newRarity = { name: '', color: '#4d9bff', drop_weight: 10 };
	}

	/** @param {RarityRow} r */
	async function removeRarity(r) {
		if (!confirm(`Supprimer la rareté « ${r.name} » ?`)) return;
		try {
			await deleteRarity(r.id);
			rarityRows = rarityRows.filter((x) => x.id !== r.id);
			notice = 'Rareté supprimée.';
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	// ---------- Réglages ----------
	async function persistSettings() {
		error = '';
		if (form.stat_labels.some((l) => !l.trim()))
			return (error = 'Les deux stats doivent avoir un nom.');
		try {
			await saveSettings(form);
			await refreshBoosterStatus();
			notice = 'Réglages enregistrés.';
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	function onKey(/** @type {KeyboardEvent} */ e) {
		if (e.key === 'Escape' && editing && !saving) close();
	}
</script>

<svelte:head>
	<title>Administration | Holberton's Card Game</title>
</svelte:head>

<svelte:window onkeydown={onKey} />

{#if !isAdmin}
	<section class="denied">
		<h1>Accès réservé</h1>
		<p>Cette page est réservée à l'administration du jeu.</p>
		<a class="btn" href="/">Revenir à l'accueil</a>
	</section>
{:else}
	<section class="admin">
		<header class="head">
			<div>
				<p class="kicker mono">Administration</p>
				<h1>Cartes et réglages</h1>
			</div>
			<div class="tabs" role="tablist">
				<button
					role="tab"
					aria-selected={tab === 'cards'}
					class:on={tab === 'cards'}
					onclick={() => (tab = 'cards')}
				>
					Cartes <span class="mono">{cards.length}</span>
				</button>
				<button
					role="tab"
					aria-selected={tab === 'rarities'}
					class:on={tab === 'rarities'}
					onclick={() => (tab = 'rarities')}
				>
					Raretés <span class="mono">{rarityRows.length}</span>
				</button>
				<button
					role="tab"
					aria-selected={tab === 'settings'}
					class:on={tab === 'settings'}
					onclick={() => (tab = 'settings')}
				>
					Réglages
				</button>
			</div>
		</header>

		{#if error}<p class="msg error" role="alert">{error}</p>{/if}
		{#if notice}
			<p class="msg ok" role="status">
				{notice}
				<button class="link" onclick={() => (notice = '')}>fermer</button>
			</p>
		{/if}

		{#if loading}
			<p class="muted">Chargement...</p>
		{:else if tab === 'cards'}
			<div class="toolbar">
				<input
					class="field search"
					type="search"
					placeholder="Rechercher un nom ou une promo"
					bind:value={search}
				/>
				<select class="field" bind:value={filter} aria-label="Filtrer les cartes">
					<option value="all">Toutes</option>
					<option value="active">En jeu</option>
					<option value="drafts">Brouillons</option>
					{#each rarityRows as r (r.id)}<option value="r:{r.id}">{r.name}</option>{/each}
				</select>
				<div class="spacer"></div>
				<label class="btn ghost file-btn">
					Importer des photos
					<input type="file" accept="image/*" multiple onchange={bulkImport} />
				</label>
				<button class="btn" onclick={() => newCard()} disabled={!rarityRows.length}
					>Nouvelle carte</button
				>
			</div>

			{#if importing && importing.done < importing.total}
				<p class="msg mono">Import en cours : {importing.done} / {importing.total}</p>
			{/if}
			{#if importing?.errors.length}
				<div class="msg error">
					{#each importing.errors as err (err)}<p>{err}</p>{/each}
				</div>
			{/if}
			{#if drafts.length}
				<div class="msg draft-bar">
					<span
						>{drafts.length} brouillon(s) : invisibles pour les joueurs et absents des boosters.</span
					>
					<button class="btn" onclick={activateDrafts}>Tout mettre en jeu</button>
				</div>
			{/if}

			{#if !rarityRows.length}
				<p class="muted">Commence par créer tes raretés dans l'onglet « Raretés ».</p>
			{:else if !shown.length}
				<p class="muted">
					Aucune carte ici. Crée ta première carte ou importe des photos d'étudiants.
				</p>
			{:else}
				<div class="grid">
					{#each shown as card (card.id)}
						<button class="tile" class:draft={!card.is_active} onclick={() => edit(card)}>
							<Card
								card={{ ...card, image_url: urls.get(card.image_path ?? '') }}
								size="sm"
								interactive={false}
							/>
							<span class="tile-meta">
								<span class="pill mono" class:pill-draft={!card.is_active}>
									{card.is_active ? 'en jeu' : 'brouillon'}
								</span>
								<span class="mono copies">{copies.get(card.id) ?? 0} ex.</span>
							</span>
						</button>
					{/each}
				</div>
			{/if}
		{:else if tab === 'rarities'}
			<p class="muted">
				Le poids fixe la fréquence : une rareté de poids 60 sort 30 fois plus souvent qu'une rareté
				de poids 2. Seules les raretés qui ont au moins une carte en jeu peuvent sortir. Ordre : de
				la plus commune à la plus rare (les effets de carte suivent cet ordre).
			</p>
			<div class="table">
				<div class="row th mono">
					<span>Ordre</span><span>Nom</span><span>Couleur</span><span>Poids</span><span
						>Chance / carte</span
					><span>Cartes</span><span></span>
				</div>
				{#each rarityRows as r, i (r.id)}
					<div class="row">
						<span class="order">
							<button
								class="mini-btn"
								onclick={() => moveRarity(i, -1)}
								disabled={i === 0}
								aria-label="Monter">↑</button
							>
							<button
								class="mini-btn"
								onclick={() => moveRarity(i, 1)}
								disabled={i === rarityRows.length - 1}
								aria-label="Descendre">↓</button
							>
						</span>
						<input class="field" bind:value={r.name} aria-label="Nom de la rareté" />
						<input class="color" type="color" bind:value={r.color} aria-label="Couleur" />
						<input
							class="field num"
							type="number"
							min="0.1"
							step="0.1"
							bind:value={r.drop_weight}
							aria-label="Poids"
						/>
						<span class="mono chance" style:color={r.color}>
							{chances.get(r.id) == null
								? 'aucune carte en jeu'
								: `${(chances.get(r.id) ?? 0).toFixed(1)} %`}
						</span>
						<span class="mono">{activeCounts.get(r.id) ?? 0} / {totalCounts.get(r.id) ?? 0}</span>
						<button
							class="link danger"
							onclick={() => removeRarity(r)}
							disabled={(totalCounts.get(r.id) ?? 0) > 0}
							title={(totalCounts.get(r.id) ?? 0) > 0 ? 'Des cartes utilisent cette rareté' : ''}
						>
							supprimer
						</button>
					</div>
				{/each}
			</div>
			<button class="btn" onclick={persistRarities}>Enregistrer les raretés</button>

			<div class="add-rarity">
				<h2>Ajouter une rareté</h2>
				<div class="inline">
					<input class="field" placeholder="Nom (ex. Mythique)" bind:value={newRarity.name} />
					<input class="color" type="color" bind:value={newRarity.color} aria-label="Couleur" />
					<input
						class="field num"
						type="number"
						min="0.1"
						step="0.1"
						bind:value={newRarity.drop_weight}
						aria-label="Poids"
					/>
					<button class="btn ghost" onclick={addRarity}>Ajouter</button>
				</div>
			</div>
		{:else}
			<div class="settings">
				<label>
					<span>Cartes par booster</span>
					<input class="field num" type="number" min="1" max="10" bind:value={form.booster_size} />
				</label>
				<label>
					<span>Délai entre deux boosters (heures)</span>
					<input
						class="field num"
						type="number"
						min="0"
						step="0.25"
						bind:value={form.cooldown_hours}
					/>
				</label>
				<label>
					<span>Nom de la stat 1</span>
					<input class="field" maxlength="8" bind:value={form.stat_labels[0]} />
				</label>
				<label>
					<span>Nom de la stat 2</span>
					<input class="field" maxlength="8" bind:value={form.stat_labels[1]} />
				</label>
				<label>
					<span>Cartes max dans un échange</span>
					<input
						class="field num"
						type="number"
						min="1"
						max="50"
						bind:value={form.max_trade_items}
					/>
				</label>
				<label>
					<span
						>Garantie de la rareté la plus haute (au plus tard au N-ième booster, 0 = désactivée)</span
					>
					<input
						class="field num"
						type="number"
						min="0"
						max="1000"
						bind:value={form.pity_threshold}
					/>
				</label>
				<button class="btn" onclick={persistSettings}>Enregistrer les réglages</button>
			</div>
		{/if}
	</section>
{/if}

{#if editing && previewCard}
	<div class="overlay" transition:fade={{ duration: 150 }}>
		<div
			class="editor"
			role="dialog"
			aria-modal="true"
			aria-label="Édition de carte"
			in:scale={{ duration: 200, start: 0.96 }}
		>
			<header class="editor-head">
				<h2>{editing.id ? 'Modifier la carte' : 'Nouvelle carte'}</h2>
				<button class="link" onclick={close} disabled={saving}>fermer</button>
			</header>

			<div class="editor-body">
				<div class="col form">
					<label>
						<span>Nom de la carte</span>
						<input
							class="field"
							maxlength="80"
							bind:value={editing.name}
							placeholder="Prénom Nom"
						/>
					</label>
					<label>
						<span>Promo ou sous-titre</span>
						<input
							class="field"
							maxlength="120"
							bind:value={editing.subtitle}
							placeholder="Cohorte C24 · Toulouse"
						/>
					</label>

					<fieldset>
						<legend>Rareté</legend>
						<div class="rarity-pick">
							{#each rarityRows as r (r.id)}
								<label
									class="rarity-opt"
									style:--rc={r.color}
									class:on={editing.rarity_id === r.id}
								>
									<input type="radio" name="rarity" value={r.id} bind:group={editing.rarity_id} />
									<i></i>{r.name}
								</label>
							{/each}
						</div>
					</fieldset>

					<fieldset>
						<legend>Stats (0 à 99)</legend>
						<div class="stats-row">
							<label class="stat">
								<span class="mono">{form.stat_labels[0]}</span>
								<input
									class="field num"
									type="number"
									min="0"
									max="99"
									bind:value={editing.stat_1}
								/>
							</label>
							<label class="stat">
								<span class="mono">{form.stat_labels[1]}</span>
								<input
									class="field num"
									type="number"
									min="0"
									max="99"
									bind:value={editing.stat_2}
								/>
							</label>
							<button class="btn ghost small" type="button" onclick={randomStats}>Au hasard</button>
						</div>
					</fieldset>

					<label>
						<span>Description (visible dans la collection)</span>
						<textarea class="field" rows="3" maxlength="1000" bind:value={editing.description}
						></textarea>
					</label>

					<label class="check">
						<input type="checkbox" bind:checked={editing.is_active} />
						<span>En jeu : la carte peut sortir dans les boosters</span>
					</label>
				</div>

				<div class="col photo">
					<p class="col-title mono">Photo</p>
					{#if photoSrc}
						<PhotoCropper
							src={photoSrc}
							bind:this={cropper}
							onpreview={(url) => (photoPreview = url)}
							onerror={(m) => (formError = m)}
						/>
					{:else if editing.image_path}
						<p class="muted small-text">Photo actuelle visible dans l'aperçu.</p>
					{:else}
						<p class="muted small-text">Aucune photo : la carte affiche les initiales.</p>
					{/if}
					<label class="btn ghost file-btn">
						{photoSrc || editing.image_path ? 'Changer de photo' : 'Choisir une photo'}
						<input type="file" accept="image/*" onchange={pickPhoto} />
					</label>
				</div>

				<div class="col preview">
					<p class="col-title mono">Aperçu</p>
					<Card card={previewCard} size="md" faceDown={showBack} />
					<button class="link" onclick={() => (showBack = !showBack)}>
						{showBack ? 'voir le recto' : 'voir le dos'}
					</button>
					{#if editing.id}
						<p class="mono muted small-text">
							{copies.get(editing.id) ?? 0} exemplaire(s) chez les joueurs
						</p>
					{/if}
				</div>
			</div>

			{#if formError}<p class="msg error" role="alert">{formError}</p>{/if}

			<footer class="editor-foot">
				{#if editing.id}
					<button
						class="link danger"
						onclick={remove}
						disabled={saving || (copies.get(editing.id) ?? 0) > 0}
						title={(copies.get(editing.id) ?? 0) > 0
							? 'Des joueurs possèdent cette carte : retire-la plutôt du jeu'
							: ''}
					>
						supprimer la carte
					</button>
				{/if}
				<div class="spacer"></div>
				{#if !editing.id}
					<button class="btn ghost" onclick={() => save(true)} disabled={saving}
						>Enregistrer et en créer une autre</button
					>
				{/if}
				<button class="btn" onclick={() => save(false)} disabled={saving}>
					{saving ? 'Enregistrement...' : 'Enregistrer'}
				</button>
			</footer>
		</div>
	</div>
{/if}

<style>
	.denied {
		display: grid;
		justify-items: center;
		gap: 14px;
		padding-top: 10vh;
		text-align: center;
	}
	.admin {
		display: grid;
		gap: 18px;
	}
	.admin > .btn {
		justify-self: start;
	}
	.head {
		display: flex;
		align-items: flex-end;
		justify-content: space-between;
		flex-wrap: wrap;
		gap: 16px;
	}
	.head h1 {
		margin: 0;
	}
	.kicker {
		margin: 0 0 4px;
		font-size: 0.72rem;
		text-transform: uppercase;
		letter-spacing: 0.12em;
		color: var(--teal);
	}
	.tabs {
		display: flex;
		gap: 4px;
		padding: 4px;
		border-radius: var(--r-pill);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.tabs button {
		padding: 7px 14px;
		border: 0;
		border-radius: var(--r-pill);
		background: none;
		color: var(--fg2);
		font: inherit;
		font-weight: 700;
		cursor: pointer;
	}
	.tabs button.on {
		background: var(--raise);
		color: var(--fg);
	}
	.tabs .mono {
		font-size: 0.7rem;
		color: var(--mut);
	}

	.msg {
		margin: 0;
		padding: 10px 14px;
		border-radius: var(--r-md);
		background: var(--panel);
		border: 1px solid var(--line2);
		font-size: 0.88rem;
	}
	.msg.error {
		color: #ff8fa3;
		border-color: rgb(255 61 106 / 35%);
	}
	.msg.error p {
		margin: 2px 0;
	}
	.msg.ok {
		display: flex;
		justify-content: space-between;
		color: #9fe0b4;
		border-color: rgb(63 191 127 / 35%);
	}
	.draft-bar {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 12px;
		flex-wrap: wrap;
		border-color: rgb(245 197 24 / 35%);
	}
	.muted {
		margin: 0;
		color: var(--fg2);
		max-width: 80ch;
		line-height: 1.5;
	}
	.small-text {
		font-size: 0.78rem;
	}

	.toolbar {
		display: flex;
		align-items: center;
		gap: 10px;
		flex-wrap: wrap;
	}
	.spacer {
		flex: 1;
	}
	.field {
		padding: 9px 12px;
		border-radius: var(--r-md);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--fg);
		font: inherit;
	}
	.field:focus {
		outline: none;
		border-color: var(--acc);
	}
	.search {
		min-width: min(280px, 100%);
	}
	.num {
		width: 90px;
	}
	textarea.field {
		resize: vertical;
	}
	.file-btn {
		position: relative;
		overflow: hidden;
	}
	.file-btn input {
		position: absolute;
		inset: 0;
		opacity: 0;
		cursor: pointer;
	}
	.btn.small {
		padding: 8px 12px;
		font-size: 0.85rem;
	}
	.link {
		background: none;
		border: 0;
		padding: 0;
		color: var(--fg2);
		font: inherit;
		font-size: 0.85rem;
		text-decoration: underline;
		cursor: pointer;
	}
	.link:disabled {
		opacity: 0.35;
		cursor: not-allowed;
	}
	.link.danger {
		color: #ff8fa3;
	}

	.grid {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(160px, 1fr));
		gap: 18px;
	}
	.tile {
		display: grid;
		justify-items: center;
		gap: 8px;
		padding: 10px 6px;
		border: 1px solid transparent;
		border-radius: var(--r-lg);
		background: none;
		color: inherit;
		font: inherit;
		cursor: pointer;
	}
	.tile:hover {
		background: var(--panel);
		border-color: var(--line2);
	}
	.tile.draft {
		opacity: 0.75;
	}
	.tile-meta {
		display: flex;
		gap: 8px;
		align-items: center;
	}
	.pill {
		padding: 2px 8px;
		border-radius: var(--r-pill);
		font-size: 0.66rem;
		text-transform: uppercase;
		background: rgb(63 191 127 / 15%);
		color: #9fe0b4;
	}
	.pill-draft {
		background: rgb(245 197 24 / 15%);
		color: var(--gold);
	}
	.copies {
		font-size: 0.7rem;
		color: var(--mut);
	}

	.table {
		display: grid;
		gap: 6px;
	}
	.row {
		display: grid;
		grid-template-columns: 70px minmax(140px, 1fr) 54px 100px 150px 80px 80px;
		align-items: center;
		gap: 10px;
	}
	.th {
		font-size: 0.68rem;
		text-transform: uppercase;
		color: var(--mut);
	}
	.order {
		display: flex;
		gap: 4px;
	}
	.mini-btn {
		width: 28px;
		height: 28px;
		border-radius: var(--r-sm);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--fg);
		cursor: pointer;
	}
	.mini-btn:disabled {
		opacity: 0.3;
		cursor: not-allowed;
	}
	.color {
		width: 44px;
		height: 34px;
		padding: 2px;
		border-radius: var(--r-sm);
		border: 1px solid var(--line2);
		background: var(--panel);
	}
	.chance {
		font-size: 0.8rem;
		font-weight: 700;
	}
	.add-rarity h2 {
		font-size: 1.1rem;
		margin: 12px 0 8px;
	}
	.inline {
		display: flex;
		gap: 10px;
		flex-wrap: wrap;
		align-items: center;
	}

	.settings {
		display: grid;
		gap: 14px;
		max-width: 420px;
	}
	.settings .btn {
		justify-self: start;
	}
	.settings label,
	.form label {
		display: grid;
		gap: 6px;
		font-size: 0.85rem;
		color: var(--fg2);
	}

	.overlay {
		position: fixed;
		inset: 0;
		z-index: 40;
		display: grid;
		place-items: center;
		padding: 16px;
		background: rgb(8 7 11 / 82%);
		backdrop-filter: blur(6px);
		overflow-y: auto;
	}
	.editor {
		width: min(1080px, 100%);
		max-height: calc(100vh - 32px);
		overflow-y: auto;
		display: grid;
		gap: 16px;
		padding: 22px;
		border-radius: var(--r-xl);
		background: var(--bg2);
		border: 1px solid var(--line2);
		box-shadow: 0 30px 80px rgb(0 0 0 / 55%);
	}
	.editor-head,
	.editor-foot {
		display: flex;
		align-items: center;
		gap: 12px;
	}
	.editor-head {
		justify-content: space-between;
	}
	.editor-head h2 {
		margin: 0;
	}
	.editor-body {
		display: grid;
		grid-template-columns: minmax(260px, 1.2fr) minmax(250px, 1fr) minmax(230px, 0.9fr);
		gap: 22px;
		align-items: start;
	}
	.col {
		display: grid;
		gap: 12px;
	}
	.col.photo,
	.col.preview {
		justify-items: center;
	}
	.col-title {
		margin: 0;
		font-size: 0.7rem;
		text-transform: uppercase;
		letter-spacing: 0.1em;
		color: var(--mut);
	}
	fieldset {
		margin: 0;
		padding: 0;
		border: 0;
		display: grid;
		gap: 8px;
	}
	legend {
		margin-bottom: 6px;
		font-size: 0.85rem;
		color: var(--fg2);
	}
	.rarity-pick {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
	}
	.rarity-opt {
		display: flex !important;
		align-items: center;
		gap: 7px;
		padding: 7px 12px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--fg) !important;
		cursor: pointer;
	}
	.rarity-opt input {
		position: absolute;
		opacity: 0;
		pointer-events: none;
	}
	.rarity-opt i {
		width: 9px;
		height: 9px;
		border-radius: 50%;
		background: var(--rc);
		box-shadow: 0 0 8px var(--rc);
	}
	.rarity-opt.on {
		border-color: var(--rc);
		background: color-mix(in srgb, var(--rc) 18%, var(--panel));
	}
	.rarity-opt:has(input:focus-visible) {
		outline: 2px solid var(--rc);
		outline-offset: 2px;
	}
	.stats-row {
		display: flex;
		align-items: flex-end;
		gap: 12px;
		flex-wrap: wrap;
	}
	.stat span {
		font-size: 0.72rem;
		text-transform: uppercase;
	}
	.check {
		display: flex !important;
		align-items: center;
		gap: 10px;
	}
	.check input {
		width: 18px;
		height: 18px;
		accent-color: var(--acc);
	}

	@media (max-width: 900px) {
		.editor-body {
			grid-template-columns: 1fr;
		}
		.row {
			grid-template-columns: 64px 1fr 48px 80px;
		}
		.row > :nth-child(n + 5) {
			grid-column: span 1;
		}
		.th > :nth-child(n + 5) {
			display: none;
		}
	}
</style>

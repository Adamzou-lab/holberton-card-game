<script>
	import { fade, scale } from 'svelte/transition';
	import Card from '#lib/components/Card.svelte';
	import PhotoCropper from '#lib/components/PhotoCropper.svelte';
	import {
		activateCards,
		deleteAnnouncement,
		deleteCard,
		deleteBooster,
		deleteCharacter,
		deleteRarity,
		deleteRateEvent,
		deleteNotification,
		loadAdminData,
		loadEvents,
		saveAnnouncement,
		saveBoosters,
		saveCard,
		saveCategories,
		saveCharacter,
		saveRarities,
		saveRateEvent,
		sendNotification,
		saveSettings
	} from '#lib/admin-api.js';
	import { intervalToHours, isGenericPhotoName, nameFromFilename, slugify } from '#lib/admin.js';
	import { useServerClock } from '#lib/clock.svelte.js';
	import { findCharacterByName, firstFreeRarity, groupByCharacter } from '#lib/characters.js';
	import { game, refreshBoosterStatus, withImageUrls } from '#lib/game.svelte.js';
	import { deName } from '#lib/format.js';
	import { autoCropFile } from '#lib/photo.js';

	/** @typedef {import('#lib/admin-api.js').CardRow} CardRow */
	/** @typedef {import('#lib/admin-api.js').CharacterRow & { id: string }} Character */
	/** @typedef {import('#lib/admin-api.js').CategoryRow} CategoryRow */
	/** @typedef {import('#lib/admin-api.js').BoosterRow} BoosterRow */
	/** @typedef {import('#lib/admin-api.js').AnnouncementRow} AnnouncementRow */
	/** @typedef {import('#lib/admin-api.js').RateEventRow} RateEventRow */
	/** @typedef {import('#lib/admin-api.js').NotificationRow} NotificationRow */
	/** @typedef {import('#lib/admin-api.js').PlayerRow} PlayerRow */
	/**
	 * @typedef {{
	 *   id?: string, title: string, body: string, gift: number | null, start: string, end: string
	 * }} AnnouncementForm
	 * @typedef {{
	 *   id?: string, name: string, rarity_id: string, multiplier: number | null, start: string,
	 *   end: string
	 * }} RateForm
	 */
	/**
	 * @typedef {{
	 *   id: string, name: string, color: string, drop_weight: number, recycle_value: number,
	 *   sort_order: number
	 * }} RarityRow
	 */

	let tab = $state(
		/** @type {'characters' | 'boosters' | 'events' | 'rarities' | 'settings'} */ ('characters')
	);
	let loading = $state(true);
	let error = $state('');
	let notice = $state('');

	let cards = $state(/** @type {(CardRow & { id: string })[]} */ ([]));
	let characters = $state(/** @type {Character[]} */ ([]));
	let categoryRows = $state(/** @type {CategoryRow[]} */ ([]));
	let boosterRows = $state(/** @type {BoosterRow[]} */ ([]));
	/** Booster dont on remplit les cases dans l'onglet Personnages. */
	let currentBooster = $state('holberton');
	let copies = $state(/** @type {Map<string, number>} */ (new Map()));
	let urls = $state(/** @type {Map<string, string>} */ (new Map()));
	let rarityRows = $state(/** @type {RarityRow[]} */ ([]));
	let form = $state({
		booster_size: 3,
		cooldown_hours: 5,
		max_trade_items: 10,
		stat_labels: ['POW', 'AURA'],
		pity_threshold: 100,
		booster_price: 100
	});

	let search = $state('');
	let filter = $state('all');

	let editing = $state(/** @type {CardRow | null} */ (null));
	/** Carte telle qu'elle était à l'ouverture de l'éditeur, pour repérer ce qui change. */
	let original = $state(/** @type {CardRow | null} */ (null));
	let photoSrc = $state(/** @type {string | null} */ (null));
	let photoPreview = $state(/** @type {string | null} */ (null));
	let cropper = $state(/** @type {{ exportBlob: () => Promise<Blob> } | undefined} */ (undefined));
	let showBack = $state(false);
	let saving = $state(false);
	let formError = $state('');

	let person = $state(/** @type {import('#lib/admin-api.js').CharacterRow | null} */ (null));
	let personError = $state('');

	let importing = $state(
		/** @type {{ done: number, total: number, errors: string[] } | null} */ (null)
	);
	let newRarity = $state({ name: '', color: '#4d9bff', drop_weight: 10, recycle_value: 10 });
	let newCategory = $state('');
	let newBooster = $state({ name: '', color: '#1e9e57' });

	let announcements = $state(/** @type {AnnouncementRow[]} */ ([]));
	let rateEvents = $state(/** @type {RateEventRow[]} */ ([]));
	/** Joueurs ayant récupéré le cadeau, par annonce. */
	let claims = $state(/** @type {Map<string, number>} */ (new Map()));
	let annForm = $state(/** @type {AnnouncementForm} */ (blankAnnouncement()));
	let annError = $state('');
	let rateForm = $state(/** @type {RateForm} */ (blankRate()));
	let rateError = $state('');
	let notifications = $state(/** @type {NotificationRow[]} */ ([]));
	/** Destinataires possibles d'une notification privée. */
	let players = $state(/** @type {PlayerRow[]} */ ([]));
	let notifForm = $state({ user_id: '', title: '', body: '' });
	let notifError = $state('');
	const clock = useServerClock();

	const isAdmin = $derived(game.profile?.is_admin === true);

	async function load() {
		error = '';
		try {
			const data = await loadAdminData();
			cards = data.cards;
			characters = data.characters;
			categoryRows = data.categories.map((c) => ({ ...c }));
			boosterRows = data.boosters.map((b) => ({ ...b }));
			if (!boosterRows.some((b) => b.id === currentBooster) && boosterRows[0]) {
				currentBooster = boosterRows[0].id;
			}
			copies = data.copies;
			rarityRows = data.rarities.map((/** @type {RarityRow} */ r) => ({ ...r }));
			form = {
				booster_size: data.settings.booster_size,
				cooldown_hours: intervalToHours(data.settings.booster_cooldown),
				max_trade_items: data.settings.max_trade_items,
				stat_labels: [...data.settings.stat_labels],
				pity_threshold: data.settings.pity_threshold,
				booster_price: data.settings.booster_price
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

	/** @param {string} id */
	const categoryName = (id) => categoryRows.find((c) => c.id === id)?.name ?? id;
	/** @param {string} id */
	const characterOf = (id) => characters.find((c) => c.id === id);

	// ---------- Personnages et cartes ----------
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
	// Taux comme si le booster contenait toutes les raretés : chaque booster ne tire que parmi les siennes.
	const chances = $derived.by(() => {
		const total = rarityRows.reduce((sum, r) => sum + Number(r.drop_weight), 0);
		return new Map(
			rarityRows.map((r) => [
				r.id,
				total > 0 && (activeCounts.get(r.id) ?? 0) > 0
					? (Number(r.drop_weight) / total) * 100
					: null
			])
		);
	});
	const drafts = $derived(cards.filter((c) => !c.is_active));
	const groups = $derived(groupByCharacter(characters, cards, rarityRows, categoryRows));
	/** Cartes par booster, pour les compteurs des onglets de booster. */
	const boosterCounts = $derived.by(() => {
		const m = new Map();
		for (const c of cards) m.set(c.booster_id, (m.get(c.booster_id) ?? 0) + 1);
		return m;
	});
	const boosterActiveCounts = $derived.by(() => {
		const m = new Map();
		for (const c of cards) if (c.is_active) m.set(c.booster_id, (m.get(c.booster_id) ?? 0) + 1);
		return m;
	});
	const currentBoosterRow = $derived(boosterRows.find((b) => b.id === currentBooster));
	/** @param {string} id */
	const boosterName = (id) => boosterRows.find((b) => b.id === id)?.name ?? id;
	const shown = $derived.by(() => {
		const q = search.trim().toLocaleLowerCase('fr');
		return groups.filter(({ character, versions }) => {
			const here = versions.filter((v) => v.booster_id === currentBooster);
			if (filter === 'drafts' && !here.some((v) => !v.is_active)) return false;
			if (filter === 'empty' && here.length) return false;
			if (filter.startsWith('c:') && character.category_id !== filter.slice(2)) return false;
			if (!q) return true;
			const text = [character.name, character.promo, ...versions.map((v) => v.title)].join(' ');
			return text.toLocaleLowerCase('fr').includes(q);
		});
	});

	/** Raretés déjà prises par les autres cartes du personnage dans le même booster. */
	const takenRarities = $derived(
		new Set(
			editing
				? cards
						.filter(
							(c) =>
								c.character_id === editing?.character_id &&
								c.booster_id === editing?.booster_id &&
								c.id !== editing?.id
						)
						.map((c) => c.rarity_id)
				: []
		)
	);

	const previewCard = $derived.by(() => {
		if (!editing) return null;
		const owner = characterOf(editing.character_id);
		return {
			...editing,
			name: owner?.name ?? editing.name,
			subtitle: owner ? owner.promo || categoryName(owner.category_id) : editing.subtitle,
			image_url: photoPreview ?? (photoSrc ? null : urls.get(editing.image_path ?? ''))
		};
	});

	/** Joueurs qui possèdent déjà un exemplaire : changer la rareté ou le booster le modifie aussi. */
	const sharedOwners = $derived.by(() => {
		if (!editing?.id || !original) return 0;
		const changed =
			editing.rarity_id !== original.rarity_id || editing.booster_id !== original.booster_id;
		return changed ? (copies.get(editing.id) ?? 0) : 0;
	});

	/**
	 * Photo illisible : on l'oublie pour que l'enregistrement n'exporte rien, et le message reste affiché.
	 * @param {string} message
	 */
	function photoFailed(message) {
		if (photoSrc) URL.revokeObjectURL(photoSrc);
		photoSrc = null;
		photoPreview = null;
		formError = message;
	}

	function resetPhoto() {
		if (photoSrc) URL.revokeObjectURL(photoSrc);
		photoSrc = null;
		photoPreview = null;
		showBack = false;
		formError = '';
	}

	/**
	 * @param {Character} character
	 * @param {string | null} [rarityId]
	 * @param {string} [boosterId] booster de la carte, par défaut celui de l'onglet
	 */
	function newCard(character, rarityId, boosterId = currentBooster) {
		const rarity =
			rarityId ??
			firstFreeRarity(
				rarityRows,
				cards
					.filter((c) => c.character_id === character.id && c.booster_id === boosterId)
					.map((c) => c.rarity_id)
			);
		if (!rarity) {
			notice = `${character.name} a déjà une carte dans chaque rareté du booster ${boosterName(boosterId)}.`;
			return close();
		}
		resetPhoto();
		original = null;
		editing = {
			character_id: character.id,
			booster_id: boosterId,
			name: character.name,
			title: '',
			subtitle: null,
			description: '',
			rarity_id: rarity,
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
		original = { ...card };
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
		if (!editing.rarity_id) return (formError = 'Choisis une rareté.');
		if (takenRarities.has(editing.rarity_id)) {
			return (formError = 'Ce personnage a déjà une carte de cette rareté.');
		}
		if (!validStat(editing.stat_1) || !validStat(editing.stat_2)) {
			return (formError = 'Les stats vont de 0 à 99.');
		}
		saving = true;
		formError = '';
		try {
			const photo = photoSrc && cropper ? await cropper.exportBlob() : null;
			const saved = await saveCard(editing, photo);
			const idx = cards.findIndex((c) => c.id === saved.id);
			if (idx >= 0) cards[idx] = saved;
			else cards = [saved, ...cards];
			await refreshUrls([saved]);
			notice = `Carte ${rarityRows.find((r) => r.id === saved.rarity_id)?.name ?? ''} ${deName(saved.name)} enregistrée.`;
			const owner = characterOf(saved.character_id);
			if (another && owner) newCard(owner, null, saved.booster_id);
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
		const rarity = rarityRows.find((r) => r.id === card.rarity_id)?.name ?? '';
		if (!confirm(`Supprimer définitivement la carte ${rarity} ${deName(card.name)} et sa photo ?`))
			return;
		saving = true;
		try {
			await deleteCard(card);
			cards = cards.filter((c) => c.id !== card.id);
			notice = `Carte ${rarity} ${deName(card.name)} supprimée.`;
			close();
		} catch (e) {
			formError = /** @type {Error} */ (e).message;
		} finally {
			saving = false;
		}
	}

	// Fiche du personnage (nom, catégorie, promo).
	/** @param {Character} [character] */
	function editPerson(character) {
		personError = '';
		person = character
			? { ...character }
			: { name: '', category_id: categoryRows[0]?.id ?? 'etudiant', promo: '' };
	}

	async function savePerson() {
		if (!person) return;
		if (!person.name.trim()) return (personError = 'Le nom est obligatoire.');
		saving = true;
		personError = '';
		try {
			const saved = await saveCharacter(person);
			const idx = characters.findIndex((c) => c.id === saved.id);
			if (idx >= 0) {
				characters[idx] = saved;
				// La base recopie le nom et la promo sur ses cartes : on fait de même à l'écran.
				const subtitle = saved.promo || categoryName(saved.category_id);
				cards = cards.map((c) =>
					c.character_id === saved.id ? { ...c, name: saved.name, subtitle } : c
				);
			} else {
				characters = [...characters, saved];
			}
			notice = `${saved.name} enregistré.`;
			person = null;
		} catch (e) {
			personError = /** @type {Error} */ (e).message;
		} finally {
			saving = false;
		}
	}

	const personVersions = $derived(
		person?.id ? cards.filter((c) => c.character_id === person?.id) : []
	);
	const personOwned = $derived(personVersions.some((c) => (copies.get(c.id) ?? 0) > 0));

	async function removePerson() {
		if (!person?.id) return;
		const id = person.id;
		const name = person.name;
		const n = personVersions.length;
		const detail = n ? ` et ses ${n} carte(s)` : '';
		if (!confirm(`Supprimer définitivement ${name}${detail} ?`)) return;
		saving = true;
		try {
			await deleteCharacter(id, personVersions);
			cards = cards.filter((c) => c.character_id !== id);
			characters = characters.filter((c) => c.id !== id);
			notice = `${name} supprimé.`;
			person = null;
		} catch (e) {
			personError = /** @type {Error} */ (e).message;
			// Une suppression partielle est possible : on recharge pour afficher l'état réel.
			await load();
		} finally {
			saving = false;
		}
	}

	// Import en lot : « adam.jpg » et « adam_2.jpg » donnent deux cartes d'Adam, dans les deux
	// raretés libres les plus basses. Un personnage inconnu est créé dans la première catégorie.
	async function bulkImport(/** @type {Event} */ e) {
		const input = /** @type {HTMLInputElement} */ (e.currentTarget);
		const files = [...(input.files ?? [])];
		input.value = '';
		if (!files.length) return;
		if (!rarityRows.length) return (error = "Crée d'abord au moins une rareté.");
		importing = { done: 0, total: files.length, errors: [] };
		const created = [];
		for (const file of files) {
			try {
				const name = nameFromFilename(file.name);
				if (isGenericPhotoName(name)) {
					throw new Error('nom de fichier sans prénom : renomme la photo (ex. adam.jpg)');
				}
				// La photo est lue avant de créer le personnage : un format illisible ne laisse pas de fiche vide.
				const photo = await autoCropFile(file);
				let owner = findCharacterByName(characters, name);
				if (!owner) {
					owner = await saveCharacter({
						name,
						category_id: categoryRows[0]?.id ?? 'etudiant',
						promo: null
					});
					characters = [...characters, owner];
				}
				const ownerId = owner.id;
				const rarity = firstFreeRarity(
					rarityRows,
					cards
						.filter((c) => c.character_id === ownerId && c.booster_id === currentBooster)
						.map((c) => c.rarity_id)
				);
				if (!rarity) {
					throw new Error(`${owner.name} a déjà une carte dans chaque rareté de ce booster`);
				}
				const saved = await saveCard(
					{
						character_id: ownerId,
						booster_id: currentBooster,
						name: owner.name,
						title: null,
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
		if (rarityRows.some((r) => !r.name.trim())) {
			error = 'Chaque rareté a un nom.';
			return false;
		}
		try {
			await saveRarities(
				rarityRows.map((r, i) => ({
					...r,
					name: r.name.trim(),
					drop_weight: Number(r.drop_weight),
					recycle_value: Number(r.recycle_value),
					sort_order: i + 1
				}))
			);
			notice = 'Raretés enregistrées.';
			return true;
		} catch (e) {
			error = /** @type {Error} */ (e).message;
			return false;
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
				recycle_value: Number(newRarity.recycle_value),
				sort_order: rarityRows.length + 1
			}
		];
		// Ligne ajoutée à l'écran avant l'enregistrement : retirée si celui-ci échoue.
		if (!(await persistRarities())) {
			rarityRows = rarityRows.filter((r) => r.id !== id);
			return;
		}
		newRarity = { name: '', color: '#4d9bff', drop_weight: 10, recycle_value: 10 };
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

	// ---------- Boosters ----------
	/** @param {number} i @param {number} dir */
	function moveBooster(i, dir) {
		const j = i + dir;
		if (j < 0 || j >= boosterRows.length) return;
		const rows = [...boosterRows];
		[rows[i], rows[j]] = [rows[j], rows[i]];
		boosterRows = rows;
	}

	async function persistBoosters() {
		error = '';
		if (boosterRows.some((b) => !b.name.trim())) {
			error = 'Chaque booster a un nom.';
			return false;
		}
		try {
			await saveBoosters(
				boosterRows.map((b, i) => ({
					...b,
					name: b.name.trim(),
					tagline: b.tagline?.trim() || null,
					sort_order: i + 1
				}))
			);
			notice = 'Boosters enregistrés.';
			return true;
		} catch (e) {
			error = /** @type {Error} */ (e).message;
			return false;
		}
	}

	async function addBooster() {
		const id = slugify(newBooster.name);
		if (!id) return (error = 'Donne un nom au booster.');
		if (boosterRows.some((b) => b.id === id)) return (error = 'Ce booster existe déjà.');
		boosterRows = [
			...boosterRows,
			{
				id,
				name: newBooster.name.trim(),
				color: newBooster.color,
				tagline: null,
				is_secret: false,
				is_active: true,
				sort_order: boosterRows.length + 1
			}
		];
		// Ligne ajoutée à l'écran avant l'enregistrement : retirée si celui-ci échoue.
		if (!(await persistBoosters())) {
			boosterRows = boosterRows.filter((b) => b.id !== id);
			return;
		}
		newBooster = { name: '', color: '#1e9e57' };
	}

	/** @param {BoosterRow} b */
	async function removeBooster(b) {
		if (!confirm(`Supprimer le booster « ${b.name} » ?`)) return;
		try {
			await deleteBooster(b.id);
			boosterRows = boosterRows.filter((x) => x.id !== b.id);
			if (currentBooster === b.id) currentBooster = boosterRows[0]?.id ?? '';
			notice = 'Booster supprimé.';
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	// ---------- Événements ----------
	const STATUS_LABEL = { soon: 'à venir', live: 'en cours', done: 'terminée' };

	function resetAnnouncement() {
		annError = '';
		annForm = blankAnnouncement();
	}

	function resetRate() {
		rateError = '';
		rateForm = blankRate();
	}

	/**
	 * Valeur d'un champ datetime-local (AAAA-MM-JJTHH:MM, heure locale).
	 * @param {string} iso
	 */
	function toLocalInput(iso) {
		const d = new Date(iso);
		const p = (/** @type {number} */ n) => String(n).padStart(2, '0');
		return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
	}

	/** Annonce vide : elle commence maintenant, sans cadeau ni fin. */
	function blankAnnouncement() {
		return { title: '', body: '', gift: 0, start: toLocalInput(new Date().toISOString()), end: '' };
	}

	/** Événement de taux vide : la rareté reste à choisir. */
	function blankRate() {
		return {
			name: '',
			rarity_id: '',
			multiplier: 2,
			start: toLocalInput(new Date().toISOString()),
			end: ''
		};
	}

	/**
	 * @param {string} start
	 * @param {string | null} end
	 * @param {number} now
	 * @returns {'soon' | 'live' | 'done'}
	 */
	function statusOf(start, end, now) {
		if (new Date(start).getTime() > now) return 'soon';
		if (end && new Date(end).getTime() <= now) return 'done';
		return 'live';
	}

	/** @param {string} iso */
	function shortDate(iso) {
		return new Date(iso).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' });
	}

	/** @param {string} start @param {string | null} end */
	function periodOf(start, end) {
		return end ? `du ${shortDate(start)} au ${shortDate(end)}` : `à partir du ${shortDate(start)}`;
	}

	/** @param {number} n */
	function giftOf(n) {
		return `${n} booster${n > 1 ? 's' : ''} offert${n > 1 ? 's' : ''}`;
	}

	/** @param {number} m */
	function multiplierOf(m) {
		return `×${Number(m).toLocaleString('fr-FR', { maximumFractionDigits: 2 })}`;
	}

	/** @param {string} text */
	function excerpt(text) {
		return text.length > 140 ? `${text.slice(0, 140).trimEnd()}...` : text;
	}

	async function refreshEvents() {
		try {
			const data = await loadEvents();
			announcements = data.announcements;
			rateEvents = data.rateEvents;
			claims = data.claims;
			notifications = data.notifications;
			players = data.players;
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	// Annonces et événements de taux : rechargés à chaque ouverture de l'onglet.
	$effect(() => {
		if (isAdmin && tab === 'events') refreshEvents();
	});

	/** @param {AnnouncementRow} a */
	function editAnnouncement(a) {
		annError = '';
		annForm = {
			id: a.id,
			title: a.title,
			body: a.body,
			gift: a.gift_boosters,
			start: toLocalInput(a.starts_at),
			end: a.ends_at ? toLocalInput(a.ends_at) : ''
		};
		document.getElementById('annonce-form')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
	}

	async function persistAnnouncement() {
		annError = '';
		const title = annForm.title.trim();
		const gift = Number(annForm.gift ?? NaN);
		if (!title) return (annError = 'Le titre est obligatoire.');
		if (!Number.isInteger(gift) || gift < 0 || gift > 10) {
			return (annError = 'Les boosters offerts vont de 0 à 10.');
		}
		if (!annForm.start) return (annError = "Indique le début de l'annonce.");
		if (annForm.end && new Date(annForm.end).getTime() <= new Date(annForm.start).getTime()) {
			return (annError = 'La fin doit être après le début.');
		}
		saving = true;
		try {
			await saveAnnouncement({
				id: annForm.id,
				title,
				body: annForm.body,
				gift_boosters: gift,
				starts_at: new Date(annForm.start).toISOString(),
				ends_at: annForm.end ? new Date(annForm.end).toISOString() : null
			});
			notice = annForm.id ? 'Annonce modifiée.' : 'Annonce publiée.';
			annForm = blankAnnouncement();
			await refreshEvents();
		} catch (e) {
			annError = /** @type {Error} */ (e).message;
		} finally {
			saving = false;
		}
	}

	/** @param {AnnouncementRow} a */
	async function removeAnnouncement(a) {
		if (
			!confirm(`Supprimer l'annonce « ${a.title} » ? Les cadeaux déjà récupérés restent acquis.`)
		) {
			return;
		}
		try {
			await deleteAnnouncement(a.id);
			if (annForm.id === a.id) resetAnnouncement();
			notice = 'Annonce supprimée.';
			await refreshEvents();
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	/** @param {RateEventRow} ev */
	function editRateEvent(ev) {
		rateError = '';
		rateForm = {
			id: ev.id,
			name: ev.name,
			rarity_id: ev.rarity_id,
			multiplier: Number(ev.multiplier),
			start: toLocalInput(ev.starts_at),
			end: toLocalInput(ev.ends_at)
		};
		document.getElementById('taux-form')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
	}

	async function persistRateEvent() {
		rateError = '';
		const name = rateForm.name.trim();
		const multiplier = Number(rateForm.multiplier ?? NaN);
		if (!name) return (rateError = 'Le nom est obligatoire.');
		if (!rateForm.rarity_id) return (rateError = 'Choisis une rareté.');
		if (!(multiplier > 0 && multiplier <= 100)) {
			return (rateError = 'Le multiplicateur doit être supérieur à 0 et au plus 100.');
		}
		if (!rateForm.start || !rateForm.end) return (rateError = 'Indique le début et la fin.');
		if (new Date(rateForm.end).getTime() <= new Date(rateForm.start).getTime()) {
			return (rateError = 'La fin doit être après le début.');
		}
		saving = true;
		try {
			await saveRateEvent({
				id: rateForm.id,
				name,
				rarity_id: rateForm.rarity_id,
				multiplier,
				starts_at: new Date(rateForm.start).toISOString(),
				ends_at: new Date(rateForm.end).toISOString()
			});
			notice = rateForm.id ? 'Événement de taux modifié.' : 'Événement de taux créé.';
			rateForm = blankRate();
			await refreshEvents();
		} catch (e) {
			rateError = /** @type {Error} */ (e).message;
		} finally {
			saving = false;
		}
	}

	/** @param {RateEventRow} ev */
	async function removeRateEvent(ev) {
		if (!confirm(`Supprimer l'événement de taux « ${ev.name} » ?`)) return;
		try {
			await deleteRateEvent(ev.id);
			if (rateForm.id === ev.id) resetRate();
			notice = 'Événement de taux supprimé.';
			await refreshEvents();
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	/** @param {string} id */
	function playerName(id) {
		return players.find((p) => p.id === id)?.username ?? 'un joueur';
	}

	async function persistNotification() {
		notifError = '';
		if (!notifForm.user_id) return (notifError = 'Choisis le joueur.');
		if (!notifForm.title.trim()) return (notifError = 'Le titre est obligatoire.');
		saving = true;
		try {
			await sendNotification(notifForm);
			notice = `Notification envoyée à ${playerName(notifForm.user_id)}.`;
			notifForm = { user_id: '', title: '', body: '' };
			await refreshEvents();
		} catch (e) {
			notifError = /** @type {Error} */ (e).message;
		} finally {
			saving = false;
		}
	}

	/** @param {NotificationRow} n */
	async function removeNotification(n) {
		if (!confirm(`Supprimer la notification « ${n.title} » ?`)) return;
		try {
			await deleteNotification(n.id);
			notice = 'Notification supprimée.';
			await refreshEvents();
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	// ---------- Réglages ----------
	async function persistSettings() {
		error = '';
		if (form.stat_labels.some((l) => !l.trim()))
			return (error = 'Les deux stats doivent avoir un nom.');
		// Contrôle avant l'envoi : un nombre entier dans les bornes, sinon rien n'est enregistré.
		/** @param {number} v @param {number} min @param {number} max */
		const entier = (v, min, max) => Number.isInteger(v) && v >= min && v <= max;
		if (!entier(form.booster_size, 1, 10)) {
			return (error = 'Les cartes par booster sont un nombre entier de 1 à 10.');
		}
		if (!(Number.isFinite(form.cooldown_hours) && form.cooldown_hours >= 0)) {
			return (error = "Le délai entre deux boosters est un nombre d'heures positif ou nul.");
		}
		if (!entier(form.max_trade_items, 1, 50)) {
			return (error = 'Les cartes max dans un échange sont un nombre entier de 1 à 50.');
		}
		if (!entier(form.pity_threshold, 0, 1000)) {
			return (error = 'La garantie est un nombre entier de 0 à 1000 (0 la désactive).');
		}
		if (!entier(form.booster_price, 1, 100000)) {
			return (error = "Le prix d'un booster est un nombre entier de 1 à 100000.");
		}
		try {
			await saveSettings(form);
			await refreshBoosterStatus();
			notice = 'Réglages enregistrés.';
		} catch (e) {
			error = /** @type {Error} */ (e).message;
		}
	}

	// Catégories de personnages : renommables (une carte sans promo affiche sa catégorie).
	async function persistCategories() {
		error = '';
		if (categoryRows.some((c) => !c.name.trim())) {
			error = 'Chaque catégorie a un nom.';
			return false;
		}
		try {
			await saveCategories(
				categoryRows.map((c, i) => ({ ...c, name: c.name.trim(), sort_order: i + 1 }))
			);
			// La base met à jour la ligne du bas des cartes concernées : on recharge.
			await load();
			notice = 'Catégories enregistrées.';
			return true;
		} catch (e) {
			error = /** @type {Error} */ (e).message;
			return false;
		}
	}

	async function addCategory() {
		const id = slugify(newCategory);
		if (!id) return (error = 'Donne un nom à la catégorie.');
		if (categoryRows.some((c) => c.id === id)) return (error = 'Cette catégorie existe déjà.');
		categoryRows = [
			...categoryRows,
			{ id, name: newCategory.trim(), sort_order: categoryRows.length + 1 }
		];
		// Ligne ajoutée à l'écran avant l'enregistrement : retirée si celui-ci échoue.
		if (!(await persistCategories())) {
			categoryRows = categoryRows.filter((c) => c.id !== id);
			return;
		}
		newCategory = '';
	}

	function onKey(/** @type {KeyboardEvent} */ e) {
		if (e.key !== 'Escape' || saving) return;
		if (editing) close();
		else if (person) person = null;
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
				<h1>Personnages et réglages</h1>
			</div>
			<div class="tabs" role="tablist">
				<button
					role="tab"
					aria-selected={tab === 'characters'}
					class:on={tab === 'characters'}
					onclick={() => (tab = 'characters')}
				>
					Personnages <span class="mono">{characters.length}</span>
				</button>
				<button
					role="tab"
					aria-selected={tab === 'boosters'}
					class:on={tab === 'boosters'}
					onclick={() => (tab = 'boosters')}
				>
					Boosters <span class="mono">{boosterRows.length}</span>
				</button>
				<button
					role="tab"
					aria-selected={tab === 'events'}
					class:on={tab === 'events'}
					onclick={() => (tab = 'events')}
				>
					Événements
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
		{:else if tab === 'characters'}
			<div class="toolbar">
				<input
					class="field search"
					type="search"
					placeholder="Rechercher un nom, une promo, un titre"
					bind:value={search}
				/>
				<select class="field" bind:value={filter} aria-label="Filtrer les personnages">
					<option value="all">Tous</option>
					{#each categoryRows as c (c.id)}<option value="c:{c.id}">{c.name}</option>{/each}
					<option value="drafts">Avec brouillons</option>
					<option value="empty">Sans carte</option>
				</select>
				<div class="spacer"></div>
				<label
					class="btn ghost file-btn"
					title="adam.jpg, adam_2.jpg : deux cartes d'Adam dans le booster {currentBoosterRow?.name ??
						''}"
				>
					Importer des photos
					<input type="file" accept="image/*" multiple onchange={bulkImport} />
				</label>
				<button class="btn" onclick={() => editPerson()}>Nouveau personnage</button>
			</div>

			<div class="booster-switch" role="group" aria-label="Booster à remplir">
				{#each boosterRows as b (b.id)}
					<button
						class:on={b.id === currentBooster}
						class:off={!b.is_active}
						style:--bc={b.color}
						aria-pressed={b.id === currentBooster}
						onclick={() => (currentBooster = b.id)}
					>
						<i></i>{b.name}
						<span class="mono"
							>{boosterActiveCounts.get(b.id) ?? 0}/{boosterCounts.get(b.id) ?? 0}</span
						>
						{#if b.is_secret}<small class="mono">secret</small>{/if}
						{#if !b.is_active}<small class="mono">désactivé</small>{/if}
					</button>
				{/each}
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
				<p class="muted">Aucun personnage ici.</p>
			{:else}
				<div class="roster">
					{#each shown as { character, versions } (character.id)}
						{@const here = versions.filter((v) => v.booster_id === currentBooster)}
						<article class="person">
							<header class="person-head">
								<div>
									<h2>{character.name}</h2>
									<p class="mono person-meta">
										<span class="cat">{categoryName(character.category_id)}</span>
										{#if character.promo}<span>{character.promo}</span>{/if}
										<span
											>{here.length} / {rarityRows.length} dans {currentBoosterRow?.name ??
												''}</span
										>
										{#if versions.length > here.length}
											<span>{versions.length} au total</span>
										{/if}
									</p>
								</div>
								<button class="link" onclick={() => editPerson(character)}>modifier</button>
							</header>
							<div class="slots">
								{#each rarityRows as r (r.id)}
									{@const card = here.find((v) => v.rarity_id === r.id)}
									{#if card}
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
									{:else}
										<button
											class="slot-empty"
											style:--rc={r.color}
											onclick={() => newCard(character, r.id)}
											aria-label="Créer la carte {r.name} {deName(
												character.name
											)} dans {currentBoosterRow?.name ?? ''}"
										>
											<span>+</span>
											<small class="mono">{r.name}</small>
										</button>
									{/if}
								{/each}
							</div>
						</article>
					{/each}
				</div>
			{/if}
		{:else if tab === 'boosters'}
			<p class="muted">
				Chaque booster ne tire que dans ses propres cartes. Le délai entre deux boosters et la
				garantie sont communs à tous. Un booster secret cache ses cartes et ses chances tant qu'on
				ne les a pas tirées. Un booster désactivé disparaît de la page d'ouverture.
			</p>
			<div class="table">
				<div class="row brow th mono">
					<span>Ordre</span><span>Nom</span><span>Couleur</span><span>Accroche</span><span
						>Secret</span
					><span>Actif</span><span>En jeu</span><span></span>
				</div>
				{#each boosterRows as b, i (b.id)}
					<div class="row brow">
						<span class="order">
							<button
								class="mini-btn"
								onclick={() => moveBooster(i, -1)}
								disabled={i === 0}
								aria-label="Monter">↑</button
							>
							<button
								class="mini-btn"
								onclick={() => moveBooster(i, 1)}
								disabled={i === boosterRows.length - 1}
								aria-label="Descendre">↓</button
							>
						</span>
						<input class="field" maxlength="40" bind:value={b.name} aria-label="Nom du booster" />
						<input class="color" type="color" bind:value={b.color} aria-label="Couleur" />
						<input
							class="field"
							maxlength="120"
							bind:value={b.tagline}
							placeholder="Phrase d'accroche"
							aria-label="Phrase d'accroche"
						/>
						<input type="checkbox" bind:checked={b.is_secret} aria-label="Booster secret" />
						<input type="checkbox" bind:checked={b.is_active} aria-label="Booster actif" />
						<span class="mono"
							>{boosterActiveCounts.get(b.id) ?? 0} / {boosterCounts.get(b.id) ?? 0}</span
						>
						<button
							class="link danger"
							onclick={() => removeBooster(b)}
							disabled={(boosterCounts.get(b.id) ?? 0) > 0}
							title={(boosterCounts.get(b.id) ?? 0) > 0 ? 'Des cartes sont dans ce booster' : ''}
						>
							supprimer
						</button>
					</div>
				{/each}
			</div>
			<button class="btn" onclick={persistBoosters}>Enregistrer les boosters</button>

			<div class="add-rarity">
				<h2>Ajouter un booster</h2>
				<div class="inline">
					<input
						class="field"
						placeholder="Nom (ex. Soirée)"
						maxlength="40"
						bind:value={newBooster.name}
					/>
					<input class="color" type="color" bind:value={newBooster.color} aria-label="Couleur" />
					<button class="btn ghost" onclick={addBooster}>Ajouter</button>
				</div>
			</div>
		{:else if tab === 'events'}
			<p class="muted">
				Une annonce s'affiche aux joueurs pendant sa période, avec un cadeau de boosters éventuel
				qu'ils récupèrent une seule fois. Un événement de taux multiplie la chance d'une rareté
				pendant sa période.
			</p>
			<div class="events">
				<section class="ev-col">
					<h2>Annonces</h2>
					{#if !announcements.length}
						<p class="muted small-text">Aucune annonce pour l'instant.</p>
					{:else}
						<div class="ev-list">
							{#each announcements as a (a.id)}
								{@const st = statusOf(a.starts_at, a.ends_at, clock.now)}
								<article class="ev-item">
									<header class="ev-head">
										<h3>{a.title}</h3>
										<span
											class="pill mono"
											class:pill-soon={st === 'soon'}
											class:pill-done={st === 'done'}>{STATUS_LABEL[st]}</span
										>
									</header>
									{#if a.body}<p class="ev-body">{excerpt(a.body)}</p>{/if}
									<p class="ev-meta mono">
										{#if a.gift_boosters > 0}
											<span>{giftOf(a.gift_boosters)}</span>
											<span>récupéré par {claims.get(a.id) ?? 0} joueur(s)</span>
										{/if}
										<span>{periodOf(a.starts_at, a.ends_at)}</span>
									</p>
									<div class="ev-actions">
										<button
											class="link"
											onclick={() => editAnnouncement(a)}
											aria-label="Modifier l'annonce {a.title}">modifier</button
										>
										<button
											class="link danger"
											onclick={() => removeAnnouncement(a)}
											aria-label="Supprimer l'annonce {a.title}">supprimer</button
										>
									</div>
								</article>
							{/each}
						</div>
					{/if}

					<div class="settings ev-form" id="annonce-form">
						<h3>{annForm.id ? "Modifier l'annonce" : 'Nouvelle annonce'}</h3>
						<label>
							<span>Titre</span>
							<input class="field" maxlength="80" bind:value={annForm.title} />
						</label>
						<label>
							<span>Message (facultatif)</span>
							<textarea class="field" rows="3" maxlength="600" bind:value={annForm.body}></textarea>
						</label>
						<label>
							<span>Boosters offerts (0 à 10)</span>
							<input
								class="field num"
								type="number"
								min="0"
								max="10"
								step="1"
								bind:value={annForm.gift}
							/>
						</label>
						<label>
							<span>Début</span>
							<input class="field" type="datetime-local" bind:value={annForm.start} />
						</label>
						<label>
							<span>Fin (facultative, vide = sans fin)</span>
							<input class="field" type="datetime-local" bind:value={annForm.end} />
						</label>
						{#if annError}<p class="msg error" role="alert">{annError}</p>{/if}
						<div class="inline">
							<button class="btn" onclick={persistAnnouncement} disabled={saving}>
								Enregistrer
							</button>
							{#if annForm.id}
								<button class="btn ghost" onclick={resetAnnouncement}> Annuler </button>
							{/if}
						</div>
					</div>
				</section>

				<section class="ev-col">
					<h2>Événements de taux</h2>
					<p class="muted small-text">Plusieurs événements sur une même rareté se cumulent.</p>
					{#if !rateEvents.length}
						<p class="muted small-text">Aucun événement de taux pour l'instant.</p>
					{:else}
						<div class="ev-list">
							{#each rateEvents as ev (ev.id)}
								{@const st = statusOf(ev.starts_at, ev.ends_at, clock.now)}
								{@const rarity = rarityRows.find((r) => r.id === ev.rarity_id)}
								<article class="ev-item">
									<header class="ev-head">
										<h3>{ev.name}</h3>
										<span
											class="pill mono"
											class:pill-soon={st === 'soon'}
											class:pill-done={st === 'done'}>{STATUS_LABEL[st]}</span
										>
									</header>
									<p class="ev-meta mono">
										<span class="rare">
											<i style:--rc={rarity?.color ?? 'var(--mut)'}></i>
											{rarity?.name ?? ev.rarity_id}
										</span>
										<span class="mult">{multiplierOf(ev.multiplier)}</span>
										<span>{periodOf(ev.starts_at, ev.ends_at)}</span>
									</p>
									<div class="ev-actions">
										<button
											class="link"
											onclick={() => editRateEvent(ev)}
											aria-label="Modifier l'événement {ev.name}">modifier</button
										>
										<button
											class="link danger"
											onclick={() => removeRateEvent(ev)}
											aria-label="Supprimer l'événement {ev.name}">supprimer</button
										>
									</div>
								</article>
							{/each}
						</div>
					{/if}

					<div class="settings ev-form" id="taux-form">
						<h3>{rateForm.id ? "Modifier l'événement" : 'Nouvel événement de taux'}</h3>
						<label>
							<span>Nom</span>
							<input
								class="field"
								maxlength="80"
								bind:value={rateForm.name}
								placeholder="Mythiques du samedi"
							/>
						</label>
						<label>
							<span>Rareté</span>
							<select class="field" bind:value={rateForm.rarity_id}>
								<option value="">Choisir une rareté</option>
								{#each rarityRows as r (r.id)}<option value={r.id}>{r.name}</option>{/each}
							</select>
						</label>
						<label>
							<span>Multiplicateur (max 100)</span>
							<input
								class="field num"
								type="number"
								min="0.5"
								max="100"
								step="0.5"
								bind:value={rateForm.multiplier}
							/>
						</label>
						<label>
							<span>Début</span>
							<input class="field" type="datetime-local" bind:value={rateForm.start} />
						</label>
						<label>
							<span>Fin</span>
							<input class="field" type="datetime-local" bind:value={rateForm.end} />
						</label>
						{#if rateError}<p class="msg error" role="alert">{rateError}</p>{/if}
						<div class="inline">
							<button class="btn" onclick={persistRateEvent} disabled={saving}>Enregistrer</button>
							{#if rateForm.id}
								<button class="btn ghost" onclick={resetRate}>Annuler</button>
							{/if}
						</div>
					</div>
				</section>

				<section class="ev-col notif-col">
					<h2>Notifications privées</h2>
					<p class="muted small-text">
						Un message que seul le joueur choisi voit, à son arrivée sur le site ou en direct.
					</p>
					<div class="notif-grid">
						<div class="settings ev-form" id="notif-form">
							<h3>Nouvelle notification</h3>
							<label>
								<span>Joueur</span>
								<select class="field" bind:value={notifForm.user_id}>
									<option value="">Choisir un joueur</option>
									{#each players as p (p.id)}<option value={p.id}>{p.username}</option>{/each}
								</select>
							</label>
							<label>
								<span>Titre</span>
								<input class="field" maxlength="80" bind:value={notifForm.title} />
							</label>
							<label>
								<span>Message (facultatif)</span>
								<textarea class="field" rows="3" maxlength="600" bind:value={notifForm.body}
								></textarea>
							</label>
							{#if notifError}<p class="msg error" role="alert">{notifError}</p>{/if}
							<div class="inline">
								<button class="btn" onclick={persistNotification} disabled={saving}>Envoyer</button>
							</div>
						</div>
						{#if !notifications.length}
							<p class="muted small-text">Aucune notification envoyée pour l'instant.</p>
						{:else}
							<div class="ev-list">
								{#each notifications as n (n.id)}
									<article class="ev-item">
										<header class="ev-head">
											<h3>{n.title}</h3>
											<span class="pill mono" class:pill-soon={!n.read_at}
												>{n.read_at ? 'lue' : 'non lue'}</span
											>
										</header>
										{#if n.body}<p class="ev-body">{excerpt(n.body)}</p>{/if}
										<p class="ev-meta mono">
											<span class="for">pour {playerName(n.user_id)}</span>
											<span>envoyée le {shortDate(n.created_at)}</span>
											{#if n.read_at}<span>lue le {shortDate(n.read_at)}</span>{/if}
										</p>
										<div class="ev-actions">
											<button
												class="link danger"
												onclick={() => removeNotification(n)}
												aria-label="Supprimer la notification {n.title}">supprimer</button
											>
										</div>
									</article>
								{/each}
							</div>
						{/if}
					</div>
				</section>
			</div>
		{:else if tab === 'rarities'}
			<p class="muted">
				Le poids fixe la fréquence : une rareté de poids 60 sort 30 fois plus souvent qu'une rareté
				de poids 2. Seules les raretés qui ont au moins une carte en jeu peuvent sortir. Ordre : de
				la plus commune à la plus rare (les effets de carte suivent cet ordre). La valeur de
				recyclage est le nombre d'Hippo Coins rapportés par un doublon recyclé.
			</p>
			<div class="table">
				<div class="row th mono">
					<span>Ordre</span><span>Nom</span><span>Couleur</span><span>Poids</span><span
						>Recyclage (HC)</span
					><span>Chance / carte*</span><span>Cartes</span><span></span>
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
						<input
							class="field num"
							type="number"
							min="0"
							step="1"
							bind:value={r.recycle_value}
							aria-label="Hippo Coins par doublon"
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
			<p class="muted small-text">
				* dans un booster qui contient toutes les raretés ; chaque booster ne tire que parmi les
				raretés qu'il possède.
			</p>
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
					<input
						class="field num"
						type="number"
						min="0"
						step="1"
						bind:value={newRarity.recycle_value}
						aria-label="Hippo Coins par doublon"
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
				<label>
					<span>Prix d'un booster (Hippo Coins)</span>
					<input
						class="field num"
						type="number"
						min="1"
						max="100000"
						bind:value={form.booster_price}
					/>
				</label>
				<button class="btn" onclick={persistSettings}>Enregistrer les réglages</button>
			</div>

			<div class="settings categories">
				<h2>Catégories de personnages</h2>
				<p class="muted small-text">
					Une carte sans promo affiche la catégorie de son personnage sous son nom.
				</p>
				{#each categoryRows as c (c.id)}
					<label>
						<span class="mono"
							>{characters.filter((p) => p.category_id === c.id).length} personnage(s)</span
						>
						<input class="field" maxlength="40" bind:value={c.name} />
					</label>
				{/each}
				<button class="btn" onclick={persistCategories}>Enregistrer les catégories</button>
				<div class="inline">
					<input
						class="field"
						maxlength="40"
						placeholder="Nouvelle catégorie"
						bind:value={newCategory}
					/>
					<button class="btn ghost" onclick={addCategory}>Ajouter</button>
				</div>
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
				<h2>
					{editing.id ? 'Modifier la carte' : 'Nouvelle carte'}
					{deName(previewCard.name)}
				</h2>
				<button class="link" onclick={close} disabled={saving}>fermer</button>
			</header>

			<div class="editor-body">
				<div class="col form">
					<p class="owner">
						<strong>{previewCard.name}</strong>
						<span class="mono">{previewCard.subtitle}</span>
					</p>
					<label>
						<span>Titre de la carte</span>
						<input
							class="field"
							maxlength="60"
							bind:value={editing.title}
							placeholder="Debug Master"
						/>
					</label>

					<fieldset>
						<legend>Booster</legend>
						<div class="rarity-pick">
							{#each boosterRows as b (b.id)}
								<label
									class="rarity-opt"
									style:--rc={b.color}
									class:on={editing.booster_id === b.id}
								>
									<input type="radio" name="booster" value={b.id} bind:group={editing.booster_id} />
									<i></i>{b.name}
								</label>
							{/each}
						</div>
					</fieldset>

					<fieldset>
						<legend>Rareté</legend>
						<div class="rarity-pick">
							{#each rarityRows as r (r.id)}
								<label
									class="rarity-opt"
									style:--rc={r.color}
									class:on={editing.rarity_id === r.id}
									class:taken={takenRarities.has(r.id)}
									title={takenRarities.has(r.id) ? 'Ce personnage a déjà cette carte' : ''}
								>
									<input
										type="radio"
										name="rarity"
										value={r.id}
										bind:group={editing.rarity_id}
										disabled={takenRarities.has(r.id)}
									/>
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
							onerror={photoFailed}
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
			{#if sharedOwners}
				<p class="msg" role="status">
					Cette carte est déjà chez {sharedOwners} joueur(s) : changer sa rareté ou son booster change
					aussi leurs exemplaires.
				</p>
			{/if}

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
						>Enregistrer et créer sa carte suivante</button
					>
				{/if}
				<button class="btn" onclick={() => save(false)} disabled={saving}>
					{saving ? 'Enregistrement...' : 'Enregistrer'}
				</button>
			</footer>
		</div>
	</div>
{/if}

{#if person}
	<div class="overlay" transition:fade={{ duration: 150 }}>
		<div
			class="editor person-editor"
			role="dialog"
			aria-modal="true"
			aria-label="Fiche du personnage"
			in:scale={{ duration: 200, start: 0.96 }}
		>
			<header class="editor-head">
				<h2>{person.id ? 'Modifier le personnage' : 'Nouveau personnage'}</h2>
				<button class="link" onclick={() => (person = null)} disabled={saving}>fermer</button>
			</header>
			<div class="col form">
				<label>
					<span>Nom</span>
					<input class="field" maxlength="80" bind:value={person.name} placeholder="Prénom" />
				</label>
				<label>
					<span>Catégorie</span>
					<select class="field" bind:value={person.category_id}>
						{#each categoryRows as c (c.id)}<option value={c.id}>{c.name}</option>{/each}
					</select>
				</label>
				<label>
					<span>Promo (facultatif, sinon la carte affiche la catégorie)</span>
					<input
						class="field"
						maxlength="120"
						bind:value={person.promo}
						placeholder="Cohorte C24 · Toulouse"
					/>
				</label>
				{#if person.id}
					<p class="muted small-text">
						Le nom et la promo s'appliquent à ses {personVersions.length} carte(s).
					</p>
				{/if}
			</div>
			{#if personError}<p class="msg error" role="alert">{personError}</p>{/if}
			<footer class="editor-foot">
				{#if person.id}
					<button
						class="link danger"
						onclick={removePerson}
						disabled={saving || personOwned}
						title={personOwned ? 'Des joueurs possèdent ses cartes' : ''}
					>
						supprimer le personnage
					</button>
				{/if}
				<div class="spacer"></div>
				<button class="btn" onclick={savePerson} disabled={saving}>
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
		flex-wrap: wrap;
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

	.booster-switch {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
	}
	.booster-switch button {
		display: flex;
		align-items: center;
		gap: 8px;
		padding: 8px 14px;
		border-radius: var(--r-pill);
		border: 1px solid var(--line2);
		background: var(--panel);
		color: var(--fg2);
		font: inherit;
		font-weight: 700;
		cursor: pointer;
	}
	.booster-switch i {
		width: 10px;
		height: 10px;
		border-radius: 3px;
		background: var(--bc);
		box-shadow: 0 0 8px var(--bc);
	}
	.booster-switch .mono {
		font-size: 0.7rem;
		font-weight: 400;
		color: var(--mut);
	}
	.booster-switch small {
		font-size: 0.62rem;
		text-transform: uppercase;
		color: var(--gold);
	}
	.booster-switch button.on {
		color: var(--fg);
		border-color: var(--bc);
		background: color-mix(in srgb, var(--bc) 18%, var(--panel));
	}
	.booster-switch button.off {
		opacity: 0.6;
	}
	.row.brow {
		grid-template-columns: 70px minmax(120px, 1fr) 54px minmax(160px, 1.5fr) 56px 50px 70px 80px;
	}
	.brow input[type='checkbox'] {
		width: 18px;
		height: 18px;
		accent-color: var(--acc);
	}
	.roster {
		display: grid;
		gap: 14px;
	}
	.person {
		display: grid;
		gap: 10px;
		padding: 14px 16px;
		border-radius: var(--r-lg);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.person-head {
		display: flex;
		align-items: flex-start;
		justify-content: space-between;
		gap: 12px;
	}
	.person-head h2 {
		margin: 0;
		font-size: 1.15rem;
	}
	.person-meta {
		display: flex;
		flex-wrap: wrap;
		gap: 6px 12px;
		margin: 4px 0 0;
		font-size: 0.72rem;
		color: var(--mut);
	}
	.person-meta .cat {
		color: var(--teal);
		text-transform: uppercase;
		letter-spacing: 0.06em;
	}
	.slots {
		display: flex;
		gap: 10px;
		overflow-x: auto;
		padding-bottom: 4px;
	}
	.slots .tile {
		flex: none;
	}
	.slot-empty {
		flex: none;
		width: 150px;
		aspect-ratio: 63 / 88;
		margin: 10px 6px;
		display: grid;
		place-content: center;
		justify-items: center;
		gap: 6px;
		border-radius: 9px;
		border: 2px dashed color-mix(in srgb, var(--rc) 45%, transparent);
		background: rgb(255 255 255 / 2%);
		color: color-mix(in srgb, var(--rc) 70%, transparent);
		font: inherit;
		cursor: pointer;
	}
	.slot-empty span {
		font-size: 2rem;
		font-weight: 800;
		line-height: 1;
	}
	.slot-empty small {
		font-size: 0.68rem;
		text-transform: uppercase;
		letter-spacing: 0.06em;
	}
	.slot-empty:hover {
		background: color-mix(in srgb, var(--rc) 10%, transparent);
		border-color: var(--rc);
	}
	.owner {
		display: grid;
		gap: 2px;
		margin: 0;
	}
	.owner strong {
		font-size: 1.2rem;
	}
	.owner span {
		font-size: 0.75rem;
		color: var(--mut);
	}
	.rarity-opt.taken {
		opacity: 0.35;
		cursor: not-allowed;
	}
	.categories h2 {
		margin: 18px 0 0;
		font-size: 1.1rem;
	}
	.person-editor {
		width: min(460px, 100%);
	}

	.table {
		display: grid;
		gap: 6px;
	}
	.row {
		display: grid;
		grid-template-columns: 70px minmax(140px, 1fr) 54px 100px 90px 150px 80px 80px;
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

	.events {
		display: grid;
		gap: 32px;
	}
	.ev-col {
		display: grid;
		gap: 14px;
		align-content: start;
	}
	.ev-col > h2 {
		margin: 0;
		font-size: 1.1rem;
	}
	.ev-list {
		display: grid;
		gap: 10px;
	}
	.ev-item {
		display: grid;
		gap: 8px;
		padding: 12px 14px;
		border-radius: var(--r-lg);
		background: var(--panel);
		border: 1px solid var(--line2);
	}
	.ev-head {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 10px;
		flex-wrap: wrap;
	}
	.ev-head h3,
	.ev-form h3 {
		margin: 0;
		font-size: 1rem;
		overflow-wrap: anywhere;
	}
	.ev-body {
		margin: 0;
		font-size: 0.88rem;
		line-height: 1.5;
		color: var(--fg2);
		overflow-wrap: anywhere;
	}
	.ev-meta {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 4px 14px;
		margin: 0;
		font-size: 0.72rem;
		color: var(--mut);
	}
	.ev-actions {
		display: flex;
		gap: 16px;
	}
	.ev-form {
		padding-top: 16px;
		border-top: 1px solid var(--line2);
	}
	.pill.pill-soon {
		background: rgb(120 205 210 / 15%);
		color: var(--teal);
	}
	.pill.pill-done {
		background: rgb(138 133 144 / 15%);
		color: var(--mut);
	}
	.rare {
		display: inline-flex;
		align-items: center;
		gap: 6px;
		color: var(--fg2);
	}
	.rare i {
		width: 9px;
		height: 9px;
		border-radius: 50%;
		background: var(--rc);
		box-shadow: 0 0 8px var(--rc);
	}
	.for {
		color: var(--gold);
	}
	.notif-grid {
		display: grid;
		gap: 16px;
		align-items: start;
	}
	.mult {
		font-size: 0.9rem;
		font-weight: 800;
		color: var(--gold);
	}
	@media (min-width: 900px) {
		.events {
			grid-template-columns: 1fr 1fr;
			align-items: start;
		}
		.notif-col {
			grid-column: 1 / -1;
		}
		.notif-grid {
			grid-template-columns: 1fr 1fr;
		}
	}

	@media (max-width: 900px) {
		.row.brow {
			grid-template-columns: 64px 1fr 48px;
		}
		.row.brow > :nth-child(4) {
			grid-column: 1 / -1;
		}
		.row.brow.th {
			display: none;
		}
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

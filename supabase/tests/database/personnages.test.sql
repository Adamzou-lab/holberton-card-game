-- Tests des personnages : versions par rareté, nom et ligne du bas synchronisés, visibilité, tirage.
-- Joueur A : ...0002.
begin;
select plan(16);

delete from public.trades;
delete from public.booster_openings;
delete from public.user_cards;
update public.profiles set last_booster_at = null, pity_counter = 0;
update public.game_settings set booster_size = 2, booster_cooldown = interval '0', pity_threshold = 0;

insert into public.characters (id, name, category_id, promo) values
  ('30000000-0000-4000-8000-000000000001', 'Perso un', 'etudiant', 'Promo test'),
  ('30000000-0000-4000-8000-000000000002', 'Perso deux', 'invite', null),
  ('30000000-0000-4000-8000-000000000003', 'Perso secret', 'staff', null);
insert into public.cards (id, character_id, title, rarity_id, is_active) values
  ('10000000-0000-4000-8000-000000000011', '30000000-0000-4000-8000-000000000001', 'Titre commune', 'commune', true),
  ('10000000-0000-4000-8000-000000000012', '30000000-0000-4000-8000-000000000001', 'Titre rare', 'rare', true),
  ('10000000-0000-4000-8000-000000000021', '30000000-0000-4000-8000-000000000002', null, 'commune', true),
  ('10000000-0000-4000-8000-000000000031', '30000000-0000-4000-8000-000000000003', null, 'commune', false);

-- Nom et ligne du bas viennent du personnage.
insert into public.cards (id, character_id, name, subtitle, rarity_id, is_active) values
  ('10000000-0000-4000-8000-000000000013', '30000000-0000-4000-8000-000000000001', 'Faux nom', 'Faux', 'epique', false);
select is((select name from public.cards where id = '10000000-0000-4000-8000-000000000013'), 'Perso un',
  'le nom de la carte est celui du personnage');
select is((select subtitle from public.cards where id = '10000000-0000-4000-8000-000000000013'), 'Promo test',
  'la ligne du bas est la promo du personnage');
select is((select subtitle from public.cards where id = '10000000-0000-4000-8000-000000000021'), 'Invité',
  'sans promo, la ligne du bas est la catégorie');

update public.characters set name = 'Perso 1' where id = '30000000-0000-4000-8000-000000000001';
select is((select count(*) from public.cards
            where character_id = '30000000-0000-4000-8000-000000000001' and name = 'Perso 1'), 3::bigint,
  'renommer un personnage renomme toutes ses cartes');
update public.character_categories set name = 'Plus-un' where id = 'invite';
select is((select subtitle from public.cards where id = '10000000-0000-4000-8000-000000000021'), 'Plus-un',
  'renommer une catégorie met à jour les cartes sans promo');

select throws_ok(
  $$insert into public.cards (character_id, rarity_id) values ('30000000-0000-4000-8000-000000000001', 'commune')$$,
  '23505', null, 'une seule version par rareté pour un personnage');
select throws_ok(
  $$delete from public.characters where id = '30000000-0000-4000-8000-000000000002'$$,
  '23503', null, 'un personnage qui a des cartes ne peut pas être supprimé');
select throws_ok(
  $$insert into public.characters (name) values ('perso deux')$$,
  '23505', null, 'deux personnages ne peuvent pas porter le même nom');

-- Joueur A
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select count(*) from public.characters where id = '30000000-0000-4000-8000-000000000001'), 1::bigint,
  'un joueur voit un personnage qui a des cartes en jeu');
select is((select count(*) from public.characters where id = '30000000-0000-4000-8000-000000000003'), 0::bigint,
  'un joueur ne voit pas un personnage qui n''a que des brouillons');
select is((select count(*) from public.character_categories), 3::bigint, 'un joueur voit les catégories');
select throws_ok(
  $$insert into public.characters (name) values ('Pirate')$$,
  '42501', null, 'un joueur ne peut pas créer de personnage');
update public.characters set name = 'Pirate' where id = '30000000-0000-4000-8000-000000000001';

reset role;
select is((select name from public.characters where id = '30000000-0000-4000-8000-000000000001'), 'Perso 1',
  'un joueur ne peut pas renommer un personnage');

-- Tirage : seules les deux cartes de Perso 1 sont en jeu.
update public.cards set is_active = (character_id = '30000000-0000-4000-8000-000000000001'
                                     and rarity_id in ('commune', 'rare'));
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is(
  (select array_agg(t.is_new_character order by t.n) from public.open_booster() with ordinality as t(
     user_card_id, card_id, character_id, booster_id, name, title, subtitle, rarity_id, image_path,
     stat_1, stat_2, is_new, is_new_character, n)),
  array[true, false],
  'la 1re carte d''un personnage est un nouveau personnage, la suivante une nouvelle version');
select is(
  (select bool_and(t.character_id = '30000000-0000-4000-8000-000000000001' and t.title like 'Titre %')
     from public.open_booster() t),
  true, 'le tirage renvoie le personnage et le titre de la version');
select is(
  (select bool_or(t.is_new_character) from public.open_booster() t),
  false, 'un personnage déjà possédé n''est plus nouveau');

select * from finish();
rollback;

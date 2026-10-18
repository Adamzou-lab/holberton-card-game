-- Tests de l'administration : brouillons privés, écritures réservées à l'admin, photos protégées.
-- Comptes du seed : admin ...0001, joueur A ...0002, joueur B ...0003.
begin;
select plan(14);

-- Préparation : une carte active et un brouillon, chacun avec sa photo.
insert into public.characters (id, name) values
  ('30000000-0000-4000-8000-000000000001', 'Test active'),
  ('30000000-0000-4000-8000-000000000002', 'Test brouillon');
insert into public.cards (id, character_id, rarity_id, is_active, image_path, stat_1, stat_2) values
  ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001', 'commune', true,
   'cards/test-active.jpg', 40, 30),
  ('10000000-0000-4000-8000-000000000002', '30000000-0000-4000-8000-000000000002', 'rare', false,
   'cards/test-brouillon.jpg', null, null);
insert into storage.objects (bucket_id, name) values
  ('card-images', 'cards/test-active.jpg'),
  ('card-images', 'cards/test-brouillon.jpg');

-- Joueur A
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select count(*) from public.cards where id = '10000000-0000-4000-8000-000000000002'), 0::bigint,
  'un joueur ne voit pas les brouillons');
select is((select count(*) from public.cards where id = '10000000-0000-4000-8000-000000000001'), 1::bigint,
  'un joueur voit les cartes actives');
select is((select count(*) from storage.objects where name = 'cards/test-brouillon.jpg'), 0::bigint,
  'un joueur ne peut pas lire la photo d''un brouillon');
select is((select count(*) from storage.objects where name = 'cards/test-active.jpg'), 1::bigint,
  'un joueur peut lire la photo d''une carte active');
select throws_ok(
  $$insert into public.cards (character_id, rarity_id) values ('30000000-0000-4000-8000-000000000001', 'rare')$$,
  '42501', null, 'un joueur ne peut pas créer de carte');
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values ('card-images', 'cards/pirate.jpg')$$,
  '42501', null, 'un joueur ne peut pas envoyer de photo');

update public.rarities set drop_weight = 1000 where id = 'legendaire';
update public.game_settings set stat_labels = array['X', 'Y'];
reset role;
select is((select drop_weight from public.rarities where id = 'legendaire'), 3::numeric,
  'un joueur ne peut pas modifier les raretés');
select is((select stat_labels from public.game_settings), array['POW', 'AURA'],
  'un joueur ne peut pas renommer les stats');

-- Un brouillon possédé par quelqu'un (carte retirée du jeu) redevient visible.
insert into public.user_cards (owner_id, card_id, obtained_via)
values ('00000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000002', 'admin');
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select is((select count(*) from public.cards where id = '10000000-0000-4000-8000-000000000002'), 1::bigint,
  'une carte retirée mais possédée reste visible');

-- Admin
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select is((select count(*) from public.cards where id = '10000000-0000-4000-8000-000000000002'), 1::bigint,
  'l''admin voit les brouillons');
select lives_ok(
  $$insert into public.cards (character_id, title, rarity_id, stat_1, stat_2, is_active)
    values ('30000000-0000-4000-8000-000000000001', 'Nouvelle version', 'epique', 77, 12, false)$$,
  'l''admin peut créer une carte avec ses stats');
select throws_ok(
  $$insert into public.cards (character_id, rarity_id, stat_1)
    values ('30000000-0000-4000-8000-000000000002', 'commune', 120)$$,
  '23514', null, 'les stats sont limitées à 0-99');
select lives_ok(
  $$insert into storage.objects (bucket_id, name) values ('card-images', 'cards/admin.jpg')$$,
  'l''admin peut envoyer une photo');
select lives_ok(
  $$update public.game_settings set stat_labels = array['CODE', 'AURA']$$,
  'l''admin peut renommer les stats');

select * from finish();
rollback;

-- Tests de la base : lancer avec `supabase test db` (base locale démarrée, seed appliqué).
-- Comptes du seed : admin ...0001, joueur A ...0002, joueur B ...0003.
begin;
select plan(20);

-- Repart d'un état propre pour les comptes de test, quel que soit l'usage en développement.
-- Tout est annulé par le rollback final.
delete from public.trades;
-- Les échanges se font entre amis : A et B le sont.
delete from public.friendships;
insert into public.friendships (requester_id, addressee_id, status) values
  ('00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000003', 'accepted');
delete from public.booster_openings;
delete from public.user_cards;
update public.profiles set last_booster_at = null, boosters_opened = 0;
update public.game_settings set booster_size = 3, booster_cooldown = interval '5 hours';

-- Sécurité : un visiteur non connecté ne peut rien ouvrir.
set local role anon;
select throws_ok('select * from public.open_booster()', '42501', null,
  'un visiteur non connecté ne peut pas ouvrir de booster');
reset role;

-- Joueur A
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select count(*) from public.open_booster()), 3::bigint,
  'un booster donne 3 cartes');
select is((select count(*) from public.user_cards
            where owner_id = '00000000-0000-4000-8000-000000000002'), 3::bigint,
  'les 3 cartes arrivent dans la collection de A');
select throws_ok('select * from public.open_booster()', 'P0001', null,
  'un second booster est refusé pendant le délai');
select is((select next_booster_at - server_now from public.booster_status()), interval '5 hours',
  'le prochain booster est annoncé dans 5 heures');
select is((select count(*) from public.booster_status()), 1::bigint,
  'le statut ne concerne que le joueur connecté');
select throws_ok(
  $$insert into public.user_cards (owner_id, card_id, obtained_via)
    select '00000000-0000-4000-8000-000000000002', id, 'admin' from public.cards limit 1$$,
  '42501', null,
  'un joueur ne peut pas s''ajouter une carte directement');

update public.profiles set is_admin = true where id = '00000000-0000-4000-8000-000000000002';
select is((select is_admin from public.profiles where id = '00000000-0000-4000-8000-000000000002'), false,
  'un joueur ne peut pas se donner les droits admin');

update public.game_settings set booster_cooldown = interval '0';
select is((select booster_cooldown from public.game_settings), interval '5 hours',
  'un joueur ne peut pas modifier les réglages');

-- Joueur B
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
select is((select count(*) from public.open_booster()), 3::bigint,
  'B ouvre aussi un booster');

-- Mémorise des exemplaires de A et de B pour les échanges.
reset role;
do $$
begin
  perform set_config('t.a1', (select id::text from public.user_cards
    where owner_id = '00000000-0000-4000-8000-000000000002' order by id limit 1), true);
  perform set_config('t.a2', (select id::text from public.user_cards
    where owner_id = '00000000-0000-4000-8000-000000000002' order by id offset 1 limit 1), true);
  perform set_config('t.b1', (select id::text from public.user_cards
    where owner_id = '00000000-0000-4000-8000-000000000003' order by id limit 1), true);
end
$$;

-- Échanges proposés par A
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select throws_ok(
  $$select public.propose_trade('00000000-0000-4000-8000-000000000003',
      array[current_setting('t.b1')::uuid], '{}')$$,
  '22023', null,
  'A ne peut pas proposer une carte qui appartient à B');

do $$
begin
  -- Échange 1 : a1 contre b1. Échange 2 : a2 contre b1 (deviendra invalide : b1 aura changé de main).
  perform set_config('t.trade1', public.propose_trade('00000000-0000-4000-8000-000000000003',
    array[current_setting('t.a1')::uuid], array[current_setting('t.b1')::uuid])::text, true);
  perform set_config('t.trade2', public.propose_trade('00000000-0000-4000-8000-000000000003',
    array[current_setting('t.a2')::uuid], array[current_setting('t.b1')::uuid])::text, true);
end
$$;

select throws_ok($$select public.respond_trade(current_setting('t.trade1')::uuid, true)$$,
  'P0002', null,
  'celui qui propose ne peut pas accepter son propre échange');

-- B répond
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000003","role":"authenticated"}', true);

select is(public.respond_trade(current_setting('t.trade1')::uuid, true), 'accepted',
  'B accepte l''échange');
select is((select owner_id from public.user_cards where id = current_setting('t.a1')::uuid),
  '00000000-0000-4000-8000-000000000003'::uuid,
  'la carte de A appartient maintenant à B');
select is((select owner_id from public.user_cards where id = current_setting('t.b1')::uuid),
  '00000000-0000-4000-8000-000000000002'::uuid,
  'la carte de B appartient maintenant à A');
select is(public.respond_trade(current_setting('t.trade2')::uuid, true), 'invalid',
  'un échange portant sur une carte qui a changé de main devient invalide');

-- Un tiers (l'admin, ici en simple joueur) ne voit pas les échanges des autres.
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select is((select count(*) from public.trades), 0::bigint,
  'un tiers ne voit pas les échanges des autres');

update public.game_settings set booster_size = 10, booster_cooldown = interval '0';
select is((select booster_size from public.game_settings), 10,
  'l''admin peut modifier les réglages');

-- Répartition des raretés sur 500 cartes (poids du seed : 60 / 28 / 10 / 2).
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
do $$
begin
  for i in 1..50 loop
    perform * from public.open_booster();
  end loop;
end
$$;

select ok(
  (select avg((c.rarity_id = 'commune')::int)
     from public.user_cards uc join public.cards c on c.id = uc.card_id
    where uc.owner_id = '00000000-0000-4000-8000-000000000002' and uc.obtained_via = 'booster')
  between 0.5 and 0.7,
  'environ 60 % de communes');
select ok(
  (select count(*) filter (where c.rarity_id = 'legendaire') < count(*) filter (where c.rarity_id = 'rare')
     from public.user_cards uc join public.cards c on c.id = uc.card_id
    where uc.owner_id = '00000000-0000-4000-8000-000000000002'),
  'les légendaires sortent moins souvent que les rares');

select * from finish();
rollback;

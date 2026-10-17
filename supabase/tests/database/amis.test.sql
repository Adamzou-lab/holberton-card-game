-- Tests du système d'amis : pseudo, demandes, échanges réservés aux amis.
-- Comptes du seed : admin ...0001, joueur A ...0002, joueur B ...0003.
begin;
select plan(22);

delete from public.trades;
delete from public.friendships;
delete from public.user_cards;
insert into public.user_cards (id, owner_id, card_id, obtained_via) values
  ('30000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000002',
   (select id from public.cards where is_active order by name limit 1), 'admin'),
  ('30000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000003',
   (select id from public.cards where is_active order by name offset 1 limit 1), 'admin');

-- Pseudos
select ok((select bool_and(nickname ~ '^[a-z0-9_.]{3,20}$') from public.profiles),
  'chaque joueur a un pseudo valide');
select is(public.nickname_base('Élodie Dupont-Martin !'), 'elodie_dupontmar',
  'la base de pseudo retire accents, espaces et caractères spéciaux');

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is(public.set_nickname('  @Adam.Z '), 'adam.z', 'un joueur peut choisir son pseudo');
select throws_ok($$select public.set_nickname('ab')$$, '22023', null, 'un pseudo trop court est refusé');
select throws_ok($$select public.set_nickname('joueur_b')$$, '23505', null, 'un pseudo déjà pris est refusé');

-- Demandes d'ami
select is(public.send_friend_request('@JOUEUR_B'), 'requested', 'demande envoyée par pseudo, sans tenir compte des majuscules');
select throws_ok($$select public.send_friend_request('joueur_b')$$, 'P0001', null, 'pas de demande en double');
select throws_ok($$select public.send_friend_request('adam.z')$$, '22023', null, 'impossible de s''ajouter soi-même');
select throws_ok($$select public.send_friend_request('personne_ici')$$, 'P0002', null, 'pseudo inconnu');

select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select is((select count(*) from public.friendships), 0::bigint, 'un tiers ne voit pas les demandes des autres');

select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
select is((select count(*) from public.friendships where status = 'pending'), 1::bigint,
  'le destinataire voit la demande reçue');
select is(public.send_friend_request('adam.z'), 'accepted',
  'demander en retour accepte automatiquement');

-- Échanges réservés aux amis
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select throws_ok(
  $$select public.propose_trade('00000000-0000-4000-8000-000000000001',
      array['30000000-0000-4000-8000-000000000001'::uuid], '{}')$$,
  'P0001', null, 'impossible d''échanger avec un joueur qui n''est pas un ami');
select lives_ok(
  $$select public.propose_trade('00000000-0000-4000-8000-000000000003',
      array['30000000-0000-4000-8000-000000000001'::uuid],
      array['30000000-0000-4000-8000-000000000002'::uuid])$$,
  'un échange entre amis est possible');

-- Retirer un ami annule les offres en attente entre eux.
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
select lives_ok($$select public.remove_friend('00000000-0000-4000-8000-000000000002')$$,
  'un joueur peut retirer un ami');
select is((select count(*) from public.friendships), 0::bigint, 'l''amitié est supprimée');
select is((select status from public.trades limit 1), 'cancelled',
  'les offres en attente entre eux sont annulées');

select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select throws_ok(
  $$select public.propose_trade('00000000-0000-4000-8000-000000000003',
      array['30000000-0000-4000-8000-000000000001'::uuid], '{}')$$,
  'P0001', null, 'plus d''échange après avoir retiré l''ami');

-- Refuser et annuler une demande
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select is(public.send_friend_request('adam.z'), 'requested', 'l''admin demande A en ami');
do $$
begin
  perform set_config('t.req', (select id::text from public.friendships limit 1), true);
end
$$;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select lives_ok($$select public.respond_friend_request(current_setting('t.req')::uuid, false)$$,
  'A refuse la demande');
select is((select count(*) from public.friendships), 0::bigint, 'une demande refusée disparaît');

select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select is(public.send_friend_request('joueur_b'), 'requested', 'une nouvelle demande reste possible ensuite');

select * from finish();
rollback;

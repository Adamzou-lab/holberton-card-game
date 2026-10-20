-- Tests des échanges : cadeaux, limite d'offres, confidentialité.
-- Comptes du seed : admin ...0001, joueur A ...0002, joueur B ...0003.
begin;
select plan(7);

-- Repart d'un état propre (annulé par le rollback final) et donne deux cartes à A.
delete from public.trades;
-- Les échanges se font entre amis : A et B le sont.
delete from public.friendships;
insert into public.friendships (requester_id, addressee_id, status) values
  ('00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000003', 'accepted');
delete from public.user_cards;
insert into public.user_cards (id, owner_id, card_id, obtained_via) values
  ('20000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000002',
   (select id from public.cards where is_active order by name limit 1), 'admin'),
  ('20000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000002',
   (select id from public.cards where is_active order by name offset 1 limit 1), 'admin');

-- Joueur A offre une carte en cadeau à B.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
do $$
begin
  perform set_config('t.gift', public.propose_trade('00000000-0000-4000-8000-000000000003',
    array['20000000-0000-4000-8000-000000000001'::uuid], '{}')::text, true);
end
$$;
select is((select item_count from public.trades where id = current_setting('t.gift')::uuid), 1,
  'un cadeau ne contient que la carte offerte');

-- Un tiers ne voit ni l'échange ni son contenu.
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select is((select count(*) from public.trade_items where trade_id = current_setting('t.gift')::uuid), 0::bigint,
  'un tiers ne voit pas le contenu d''un échange');

-- B accepte le cadeau.
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
select is((select count(*) from public.trade_items where trade_id = current_setting('t.gift')::uuid), 1::bigint,
  'le destinataire voit le contenu de l''offre');
select is(public.respond_trade(current_setting('t.gift')::uuid, true), 'accepted',
  'B accepte le cadeau');
select is((select owner_id from public.user_cards where id = '20000000-0000-4000-8000-000000000001'),
  '00000000-0000-4000-8000-000000000003'::uuid,
  'la carte offerte appartient maintenant à B');

-- Limite : 20 offres en attente au plus.
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
-- Un exemplaire ne peut être engagé que dans une offre à la fois : A reçoit 21 exemplaires.
reset role;
insert into public.user_cards (id, owner_id, card_id, obtained_via)
select ('21000000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid,
       '00000000-0000-4000-8000-000000000002',
       (select id from public.cards where is_active order by name limit 1), 'admin'
  from generate_series(1, 21) g;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
do $$
begin
  for i in 1..20 loop
    perform public.propose_trade('00000000-0000-4000-8000-000000000003',
      array[('21000000-0000-4000-8000-' || lpad(i::text, 12, '0'))::uuid], '{}');
  end loop;
end
$$;
select is((select count(*) from public.trades
            where proposer_id = '00000000-0000-4000-8000-000000000002' and status = 'pending'), 20::bigint,
  '20 offres en attente sont acceptées');
select throws_ok(
  $$select public.propose_trade('00000000-0000-4000-8000-000000000003',
      array['21000000-0000-4000-8000-000000000021'::uuid], '{}')$$,
  'P0001', null, 'la 21e offre en attente est refusée');

select * from finish();
rollback;

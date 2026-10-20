-- Un exemplaire ne peut être proposé que dans une seule offre en cours.
-- Joueurs A (...0002) et B (...0003), amis dans le seed.
begin;
select plan(3);

delete from public.trades;
delete from public.user_cards;
insert into public.user_cards (id, owner_id, card_id, obtained_via) values
  ('70000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000002',
   (select id from public.cards where is_active order by name limit 1), 'admin');

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select lives_ok(
  $$select public.propose_trade('00000000-0000-4000-8000-000000000003',
      array['70000000-0000-4000-8000-000000000001']::uuid[], '{}')$$,
  'un exemplaire libre peut être proposé');
select throws_ok(
  $$select public.propose_trade('00000000-0000-4000-8000-000000000003',
      array['70000000-0000-4000-8000-000000000001']::uuid[], '{}')$$,
  'P0001', 'Un de tes exemplaires est déjà engagé dans une autre offre en cours',
  'le même exemplaire ne part pas dans deux offres');

select public.cancel_trade((select id from public.trades limit 1));
select lives_ok(
  $$select public.propose_trade('00000000-0000-4000-8000-000000000003',
      array['70000000-0000-4000-8000-000000000001']::uuid[], '{}')$$,
  'une fois l''offre annulée, l''exemplaire se propose de nouveau');

select * from finish();
rollback;

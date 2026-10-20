-- Comptage des exemplaires réservé à l'admin, et cartes possédées impossibles à supprimer.
begin;
select plan(4);

delete from public.trades;
delete from public.user_cards;
insert into public.user_cards (owner_id, card_id, obtained_via)
select '00000000-0000-4000-8000-000000000002', id, 'admin'
  from public.cards where is_active order by name, id limit 1;
insert into public.user_cards (owner_id, card_id, obtained_via)
select '00000000-0000-4000-8000-000000000003', id, 'admin'
  from public.cards where is_active order by name, id limit 1;

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select throws_ok('select * from public.admin_copy_counts()', '42501', null,
  'un joueur ne peut pas lire le comptage de l''admin');

select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select is((select copies from public.admin_copy_counts()
            where card_id = (select id from public.cards where is_active order by name, id limit 1)), 2,
  'l''admin voit le nombre d''exemplaires de chaque carte');
select throws_ok(
  $$delete from public.cards where id = (select id from public.cards where is_active order by name, id limit 1)$$,
  '23503', null, 'une carte possédée par un joueur ne peut pas être supprimée');
select lives_ok(
  $$delete from public.cards where id = (select id from public.cards c
      where not exists (select 1 from public.user_cards uc where uc.card_id = c.id) limit 1)$$,
  'une carte que personne ne possède peut être supprimée');

select * from finish();
rollback;

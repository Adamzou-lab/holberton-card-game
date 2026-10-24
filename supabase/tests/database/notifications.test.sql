-- Tests des notifications privées : seul le destinataire la lit et la marque comme lue.
-- Joueur A : ...0002 (destinataire), joueur B : ...0003.
begin;
select plan(6);

insert into public.notifications (id, user_id, title, body) values
  ('82000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000002',
   'Bravo', 'Collection complète');

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000003","role":"authenticated"}', true);

select is((select count(*) from public.notifications), 0::bigint,
  'un autre joueur ne voit pas la notification');
select public.read_notifications(array['82000000-0000-4000-8000-000000000001']::uuid[]);
select throws_ok(
  $$ insert into public.notifications (user_id, title) values ('00000000-0000-4000-8000-000000000003', 'Faux') $$,
  '42501', null, 'un joueur ne peut pas envoyer de notification');

select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select count(*) from public.notifications), 1::bigint,
  'le destinataire voit sa notification');
select is((select read_at from public.notifications), null,
  'un autre joueur ne peut pas la marquer comme lue');
select public.read_notifications(array['82000000-0000-4000-8000-000000000001']::uuid[]);
select isnt((select read_at from public.notifications), null,
  'le destinataire la marque comme lue');
select is((select count(*) from public.notifications where title = 'Faux'), 0::bigint,
  'aucune notification envoyée par un joueur');

select * from finish();
rollback;

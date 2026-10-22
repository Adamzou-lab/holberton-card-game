-- Tests des événements : annonces, cadeaux, boosters offerts et événements de taux.
-- Joueur A : ...0002.
begin;
select plan(10);

delete from public.trades;
delete from public.booster_openings;
delete from public.user_cards;
delete from public.announcements;
delete from public.rate_events;
update public.boosters set is_active = true;
update public.game_settings set booster_cooldown = interval '3 hours', pity_threshold = 0;
update public.profiles set gift_boosters = 0, last_booster_at = now() - interval '1 hour'
 where id = '00000000-0000-4000-8000-000000000002';

insert into public.announcements (id, title, body, gift_boosters, starts_at, ends_at) values
  ('80000000-0000-4000-8000-000000000001', 'Nouvelles cartes', 'Un booster offert', 1,
   now() - interval '1 hour', now() + interval '2 days'),
  ('80000000-0000-4000-8000-000000000002', 'Terminé', 'Trop tard', 1,
   now() - interval '3 days', now() - interval '1 day'),
  ('80000000-0000-4000-8000-000000000003', 'À venir', 'Plus tard', 0,
   now() + interval '1 day', null);

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select count(*) from public.announcements), 1::bigint,
  'un joueur ne voit que les annonces en cours');
select is(public.claim_announcement('80000000-0000-4000-8000-000000000001'), 1,
  'le cadeau d''une annonce en cours se récupère');
select throws_ok($$select public.claim_announcement('80000000-0000-4000-8000-000000000001')$$,
  'P0001', 'Tu as déjà récupéré ce cadeau', 'un cadeau ne se récupère qu''une fois');
select throws_ok($$select public.claim_announcement('80000000-0000-4000-8000-000000000002')$$,
  'P0001', 'Ce cadeau n''est plus disponible', 'le cadeau d''une annonce terminée est perdu');
select throws_ok($$insert into public.announcements (title) values ('Pirate')$$,
  '42501', null, 'un joueur ne peut pas créer d''annonce');

-- Booster offert : s'ouvre pendant le délai, sans le relancer.
select is((select count(*)::int from public.open_gift_booster('holberton')),
  (select booster_size from public.game_settings), 'un booster offert s''ouvre pendant le délai');
select is((select gift_boosters from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 0,
  'le booster offert est consommé');
select is((select last_booster_at < now() - interval '50 minutes' from public.profiles
            where id = '00000000-0000-4000-8000-000000000002'), true,
  'un booster offert ne relance pas le délai');
select throws_ok($$select * from public.open_gift_booster('holberton')$$,
  'P0001', 'Tu n''as pas de booster offert', 'sans booster offert, rien ne s''ouvre');

-- Événement de taux : seul l'événement en cours compte.
reset role;
insert into public.rate_events (name, rarity_id, multiplier, starts_at, ends_at) values
  ('Week-end Mythique', 'mythique', 5, now() - interval '1 hour', now() + interval '1 day'),
  ('Plus tard', 'mythique', 3, now() + interval '2 days', now() + interval '3 days');
select is(private.rate_multiplier('mythique'), 5::numeric,
  'seul l''événement en cours multiplie le taux');

select * from finish();
rollback;

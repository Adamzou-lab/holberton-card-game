-- Tests de la garantie de la rareté la plus haute (mythique dans le seed).
-- Joueur A : ...0002.
begin;
select plan(8);

delete from public.trades;
delete from public.booster_openings;
delete from public.user_cards;
update public.profiles set last_booster_at = null, pity_counter = 0;
update public.game_settings set booster_size = 3, booster_cooldown = interval '0', pity_threshold = 3;
-- La mythique ne sort quasiment jamais d'elle-même : seule la garantie peut la donner.
update public.rarities set drop_weight = 0.000001 where id = 'mythique';

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select pity_left from public.booster_status()), 3, 'garantie annoncée dans 3 boosters');

do $$
begin
  perform * from public.open_booster();
  perform * from public.open_booster();
end
$$;
select is((select pity_counter from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 2,
  'le compteur avance à chaque booster sans mythique');
select is((select pity_left from public.booster_status()), 1, 'plus qu''un booster avant la garantie');

select is(
  (select count(*) from public.open_booster() where rarity_id = 'mythique') >= 1, true,
  'le 3e booster contient une mythique grâce à la garantie');
select is((select pity_counter from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 0,
  'le compteur repart de zéro après une mythique');

-- Une mythique obtenue naturellement remet aussi le compteur à zéro.
reset role;
update public.rarities set drop_weight = 1000000 where id = 'mythique';
update public.profiles set pity_counter = 1 where id = '00000000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
do $$
begin
  perform * from public.open_booster();
end
$$;
select is((select pity_counter from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 0,
  'une mythique naturelle remet le compteur à zéro');

-- Garantie désactivée (0) : rien n'est annoncé.
reset role;
update public.game_settings set pity_threshold = 0;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select is((select pity_left from public.booster_status()), null::int, 'garantie désactivée : rien d''annoncé');
update public.profiles set pity_counter = 999 where id = '00000000-0000-4000-8000-000000000002';
select is((select pity_counter from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 0,
  'un joueur ne peut pas modifier son compteur');

select * from finish();
rollback;

-- Garantie et boosters à thème : seule la plus haute rareté du jeu (ou la garantie utilisée) remet
-- le compteur à zéro. Five ne contient que des Communes et des Rares dans le seed.
begin;
select plan(4);

delete from public.trades;
delete from public.booster_openings;
delete from public.user_cards;
update public.profiles set last_booster_at = null, pity_counter = 5
 where id = '00000000-0000-4000-8000-000000000002';
update public.game_settings set booster_size = 3, booster_cooldown = interval '0', pity_threshold = 100;
update public.boosters set is_active = true;
-- Dans Five, la Rare (sa meilleure rareté) sort à coup sûr.
update public.rarities set drop_weight = 1000000 where id = 'rare';

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select count(*) from public.open_booster('five') t where t.rarity_id = 'rare'), 3::bigint,
  'le booster Five donne sa meilleure rareté');
select is((select pity_counter from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 6,
  'la meilleure rareté d''un petit booster ne remet pas la garantie Mythique à zéro');

-- La garantie s'applique au booster suivant : elle est utilisée, le compteur repart.
reset role;
update public.game_settings set pity_threshold = 7;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select is((select count(*) >= 1 from public.open_booster('five') t where t.rarity_id = 'rare'), true,
  'la garantie donne la meilleure rareté du booster ouvert');
select is((select pity_counter from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 0,
  'une garantie utilisée remet le compteur à zéro');

select * from finish();
rollback;

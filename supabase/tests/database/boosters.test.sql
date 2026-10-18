-- Tests des boosters à thème : tirage par booster, délai commun, garantie, booster secret.
-- Joueur A : ...0002. Cartes d'exemple du seed dans les boosters randonnee, five et mystere.
begin;
select plan(12);

delete from public.trades;
delete from public.booster_openings;
delete from public.user_cards;
update public.profiles set last_booster_at = null, pity_counter = 0;
update public.game_settings set booster_size = 3, booster_cooldown = interval '0', pity_threshold = 0;

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select bool_and(t.booster_id = 'randonnee') from public.open_booster('randonnee') t), true,
  'un booster ne tire que dans ses propres cartes');
select is((select booster_id from public.booster_openings order by opened_at desc limit 1), 'randonnee',
  'l''ouverture garde le booster choisi');
select is((select count(*) from public.cards where booster_id = 'mystere'), 0::bigint,
  'les cartes du booster secret sont cachées');
select is((select card_count from public.booster_list() where id = 'mystere'), null::int,
  'le booster secret ne dit pas combien il a de cartes');
select is((select available from public.booster_list() where id = 'mystere'), true,
  'le booster secret peut quand même s''ouvrir');
select is((select card_count from public.booster_list() where id = 'five'),
  (select count(*)::int from public.cards where booster_id = 'five' and is_active),
  'les autres boosters annoncent leur nombre de cartes');
select throws_ok($$select * from public.open_booster('inconnu')$$, 'P0001', 'Booster indisponible',
  'un booster inconnu ne s''ouvre pas');

-- Garantie à chaque booster : la dernière carte est de la plus haute rareté du booster ouvert.
reset role;
update public.game_settings set pity_threshold = 1;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select is(
  (select count(*) from public.open_booster('randonnee') t
    where t.rarity_id = (
      select r.id from public.rarities r
       where exists (select 1 from public.cards c
                      where c.booster_id = 'randonnee' and c.rarity_id = r.id and c.is_active)
       order by r.sort_order desc limit 1)) >= 1,
  true, 'la garantie donne la plus haute rareté du booster ouvert');

-- Délai commun : après un booster Randonnée, le Holberton attend aussi.
reset role;
update public.game_settings set pity_threshold = 0, booster_cooldown = interval '5 hours';
update public.boosters set is_active = false where id = 'five';
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select throws_like($$select * from public.open_booster('holberton')$$, 'Prochain booster disponible%',
  'le délai est commun à tous les boosters');

reset role;
update public.profiles set last_booster_at = null where id = '00000000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select throws_ok($$select * from public.open_booster('five')$$, 'P0001', 'Booster indisponible',
  'un booster désactivé ne s''ouvre pas');

reset role;
select lives_ok(
  $$insert into public.cards (character_id, booster_id, rarity_id)
    select id, 'five', 'commune' from public.characters where name = 'Adam'$$,
  'un personnage peut avoir la même rareté dans un autre booster');
insert into public.user_cards (owner_id, card_id, obtained_via)
select '00000000-0000-4000-8000-000000000002', id, 'admin'
  from public.cards where booster_id = 'mystere' order by rarity_id limit 1;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select is((select count(*) from public.cards where booster_id = 'mystere'), 1::bigint,
  'une carte secrète tirée devient visible');

select * from finish();
rollback;

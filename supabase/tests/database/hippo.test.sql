-- Tests des Hippo Coins : recyclage des doublons et achat de boosters.
-- Joueur A : ...0002, joueur B : ...0003 (amis dans le seed). Commune Holberton de Niko : 5 HC.
begin;
select plan(17);

delete from public.trades;
delete from public.booster_openings;
delete from public.user_cards;
update public.profiles set last_booster_at = null, pity_counter = 0, hippo_coins = 0;
update public.game_settings
   set booster_size = 3, booster_cooldown = interval '5 hours', pity_threshold = 0, booster_price = 100;

-- A possède 3 exemplaires de la Commune de Niko et 1 Rare de Soufiane.
insert into public.user_cards (id, owner_id, card_id, obtained_via, obtained_at)
select v.id, '00000000-0000-4000-8000-000000000002', c.id, 'admin', now() - v.age
  from (values
    ('50000000-0000-4000-8000-000000000001'::uuid, 'Niko', 'commune', interval '3 days'),
    ('50000000-0000-4000-8000-000000000002'::uuid, 'Niko', 'commune', interval '2 days'),
    ('50000000-0000-4000-8000-000000000003'::uuid, 'Niko', 'commune', interval '1 day'),
    ('50000000-0000-4000-8000-000000000004'::uuid, 'Soufiane', 'rare', interval '1 day')
  ) as v (id, character_name, rarity_id, age)
  join public.characters ch on ch.name = v.character_name
  join public.cards c on c.character_id = ch.id and c.rarity_id = v.rarity_id and c.booster_id = 'holberton';

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select results_eq('select copies, coins from public.recycle_preview()', $$values (2, 10)$$,
  'l''aperçu compte les doublons et leur valeur');
select throws_ok($$select * from public.buy_boosters('holberton', 1)$$, 'P0001', 'Pas assez d''Hippo Coins',
  'pas d''achat sans assez d''Hippo Coins');
select results_eq('select rarity_id, copies, coins from public.recycle_preview_by_rarity()',
  $$values ('commune'::text, 2, 10)$$, 'l''aperçu par rareté ne liste que les raretés avec des doublons');
select results_eq($$select copies, coins from public.recycle_duplicates(null, array['rare'])$$,
  $$values (0, 0)$$, 'seules les raretés choisies sont recyclées');
select is((select count(*) from public.user_cards where owner_id = '00000000-0000-4000-8000-000000000002'),
  4::bigint, 'les doublons des raretés non choisies restent');
select results_eq('select copies, coins from public.recycle_duplicates()', $$values (2, 10)$$,
  'le recyclage rapporte la valeur des doublons');
select is((select hippo_coins from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 10,
  'le solde est crédité');
select is((select id from public.user_cards where owner_id = '00000000-0000-4000-8000-000000000002'
            and id::text like '50000000-0000-4000-8000-00000000000_' and id <> '50000000-0000-4000-8000-000000000004'),
  '50000000-0000-4000-8000-000000000001'::uuid, 'on garde l''exemplaire le plus ancien');
select results_eq('select copies, coins from public.recycle_duplicates()', $$values (0, 0)$$,
  'une carte unique ne se recycle pas');

update public.profiles set hippo_coins = 99999 where id = '00000000-0000-4000-8000-000000000002';
reset role;
select is((select hippo_coins from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 10,
  'un joueur ne peut pas modifier son solde');

-- Un exemplaire proposé dans un échange en cours ne se recycle pas, et on garde un exemplaire libre.
insert into public.user_cards (id, owner_id, card_id, obtained_via)
select v.id, '00000000-0000-4000-8000-000000000002',
       (select card_id from public.user_cards where id = '50000000-0000-4000-8000-000000000001'), 'admin'
  from (values ('50000000-0000-4000-8000-000000000005'::uuid), ('50000000-0000-4000-8000-000000000006'::uuid))
    as v (id);
insert into public.trades (id, proposer_id, recipient_id, item_count) values
  ('60000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000002',
   '00000000-0000-4000-8000-000000000003', 1);
insert into public.trade_items (trade_id, user_card_id, side) values
  ('60000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 'offered');
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select results_eq(
  $$select copies from public.recycle_duplicates((select card_id from public.user_cards
                                                    where id = '50000000-0000-4000-8000-000000000001'))$$,
  $$values (1)$$, 'la carte proposée et un exemplaire libre sont gardés');
select is((select count(*) from public.user_cards where id in (
            '50000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000005')), 2::bigint,
  'l''exemplaire en échange reste dans la collection');

-- Achat : sans toucher au délai du booster gratuit.
reset role;
update public.profiles set hippo_coins = 1000, last_booster_at = now() - interval '1 hour'
 where id = '00000000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select results_eq(
  $$select count(*)::int, count(distinct pack)::int from public.buy_boosters('holberton', 5)$$,
  $$values (15, 5)$$, '5 boosters achetés donnent 15 cartes');
select is((select hippo_coins from public.profiles where id = '00000000-0000-4000-8000-000000000002'), 500,
  'le prix est débité');
select is((select last_booster_at < now() - interval '50 minutes' from public.profiles
            where id = '00000000-0000-4000-8000-000000000002'), true,
  'un achat ne touche pas au délai du booster gratuit');
select is((select bool_and(booster_id = 'mystere') from public.buy_boosters('mystere', 1)), true,
  'le booster Mystère s''achète aussi');
select throws_ok($$select * from public.buy_boosters('holberton', 6)$$, 'P0001',
  'Entre 1 et 5 boosters à la fois', 'pas plus de 5 boosters à la fois');

select * from finish();
rollback;

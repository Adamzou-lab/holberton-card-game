-- Tests de l'accueil : fil des gros tirages et podium des collectionneurs.
-- Joueur A : ...0002, joueur B : ...0003. Cartes du seed : Adam mythique, Noham légendaire, Niko commune.
begin;
select plan(9);

delete from public.trades;
delete from public.booster_openings;
delete from public.user_cards;

insert into public.user_cards (id, owner_id, card_id, obtained_via) values
  ('40000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000002',
   (select c.id from public.cards c join public.characters ch on ch.id = c.character_id
     where ch.name = 'Adam' and c.rarity_id = 'mythique' and c.booster_id = 'holberton'), 'booster'),
  ('40000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000002',
   (select c.id from public.cards c join public.characters ch on ch.id = c.character_id
     where ch.name = 'Niko' and c.rarity_id = 'commune' and c.booster_id = 'holberton'), 'booster'),
  ('40000000-0000-4000-8000-000000000003', '00000000-0000-4000-8000-000000000003',
   (select c.id from public.cards c join public.characters ch on ch.id = c.character_id
     where ch.name = 'Noham' and c.rarity_id = 'legendaire' and c.booster_id = 'holberton'), 'booster');
insert into public.booster_openings (user_id, opened_at, user_card_ids, card_ids)
select o.user_id, o.opened_at, o.ids,
       array(select uc.card_id from unnest(o.ids) with ordinality u (id, n)
               join public.user_cards uc on uc.id = u.id order by u.n)
  from (values
    ('00000000-0000-4000-8000-000000000002'::uuid, now() - interval '1 hour',
     array['40000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000002']::uuid[]),
    ('00000000-0000-4000-8000-000000000003'::uuid, now(),
     array['40000000-0000-4000-8000-000000000003']::uuid[])
  ) as o (user_id, opened_at, ids);

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);

select is((select count(*) from public.recent_big_pulls()), 2::bigint,
  'seules les deux plus hautes raretés apparaissent');
select is((select rarity_id from public.recent_big_pulls() limit 1), 'legendaire',
  'le tirage le plus récent vient en premier');
select is((select player_id from public.top_collectors() limit 1), '00000000-0000-4000-8000-000000000002'::uuid,
  'le joueur qui a le plus de cartes différentes est premier');
select is((select distinct_cards from public.top_collectors() limit 1), 2::bigint,
  'le podium compte les cartes différentes');

-- La mythique change de main : le tirage reste attribué à celui qui l'a ouverte.
reset role;
update public.user_cards set owner_id = '00000000-0000-4000-8000-000000000003'
 where id = '40000000-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
select is((select player_id from public.recent_big_pulls() where rarity_id = 'mythique'),
  '00000000-0000-4000-8000-000000000002'::uuid,
  'un tirage reste attribué à son auteur après un échange');

-- Pas de spoil : A ne possède pas la Légendaire de Noham tirée par B, il n'en voit que la rareté.
select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select is((select name from public.recent_big_pulls() where rarity_id = 'legendaire'), null,
  'une carte qu''on ne possède pas reste cachée dans le fil');
reset role;
insert into public.user_cards (owner_id, card_id, obtained_via)
select '00000000-0000-4000-8000-000000000002', card_id, 'admin'
  from public.user_cards where id = '40000000-0000-4000-8000-000000000003';
set local role authenticated;
select is((select name from public.recent_big_pulls() where rarity_id = 'legendaire'), 'Noham',
  'une carte qu''on possède s''affiche dans le fil');

set local role anon;
select throws_ok('select * from public.recent_big_pulls()', '42501', null,
  'un visiteur non connecté ne voit pas le fil');
select throws_ok('select * from public.top_collectors()', '42501', null,
  'un visiteur non connecté ne voit pas le podium');

select * from finish();
rollback;

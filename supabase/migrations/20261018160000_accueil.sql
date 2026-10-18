-- Accueil : derniers gros tirages et meilleurs collectionneurs.

create index booster_openings_recent_idx on public.booster_openings (opened_at desc);

-- Dernières cartes des deux plus hautes raretés sorties des boosters, avec le joueur qui les a tirées
-- (même si la carte a été échangée depuis). L'historique des boosters reste privé : la fonction
-- n'expose que ces tirages-là.
create function public.recent_big_pulls(p_limit int default 12)
returns table (
  pulled_at timestamptz,
  player_id uuid,
  username text,
  nickname text,
  avatar_url text,
  card_id uuid,
  character_id uuid,
  name text,
  title text,
  rarity_id text,
  image_path text
)
language sql
stable
security definer
set search_path = ''
as $$
  with top as (
    select r.id from public.rarities r order by r.sort_order desc limit 2
  )
  select bo.opened_at, p.id, p.username, p.nickname, p.avatar_url,
         c.id, c.character_id, c.name, c.title, c.rarity_id, c.image_path
    from public.booster_openings bo
    cross join lateral unnest(bo.user_card_ids) as u (user_card_id)
    join public.user_cards uc on uc.id = u.user_card_id
    join public.cards c on c.id = uc.card_id
    join public.profiles p on p.id = bo.user_id
   where auth.uid() is not null
     and c.rarity_id in (select top.id from top)
   order by bo.opened_at desc
   limit least(greatest(coalesce(p_limit, 12), 1), 50)
$$;

-- Joueurs qui ont le plus de cartes différentes (collections déjà visibles de tous les joueurs).
create function public.top_collectors(p_limit int default 3)
returns table (
  player_id uuid,
  username text,
  nickname text,
  avatar_url text,
  distinct_cards bigint,
  total_cards bigint
)
language sql
stable
set search_path = ''
as $$
  select p.id, p.username, p.nickname, p.avatar_url, count(distinct uc.card_id), count(*)
    from public.user_cards uc
    join public.profiles p on p.id = uc.owner_id
   group by p.id
   order by count(distinct uc.card_id) desc, count(*) desc, min(uc.obtained_at)
   limit least(greatest(coalesce(p_limit, 3), 1), 20)
$$;

revoke execute on function public.recent_big_pulls(int), public.top_collectors(int) from public, anon;
grant execute on function public.recent_big_pulls(int), public.top_collectors(int) to authenticated;

-- Fil des gros tirages : une carte n'y est montrée (nom, titre, personnage, photo) qu'à ceux qui
-- possèdent eux-mêmes cette carte. Les autres voient seulement la rareté, le booster, le joueur et
-- l'heure : pas de spoil, même en lisant la réponse du serveur.

create or replace function public.recent_big_pulls(p_limit int default 12)
returns table (
  pulled_at timestamptz,
  player_id uuid,
  username text,
  nickname text,
  avatar_url text,
  card_id uuid,
  character_id uuid,
  booster_id text,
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
  ),
  pulls as (
    select bo.opened_at, p.id as player_id, p.username, p.nickname, p.avatar_url, c.*,
           exists (
             select 1 from public.user_cards mine
              where mine.owner_id = auth.uid() and mine.card_id = c.id
           ) as owned
      from public.booster_openings bo
      cross join lateral unnest(bo.card_ids) as u (card_id)
      join public.cards c on c.id = u.card_id
      join public.profiles p on p.id = bo.user_id
     where auth.uid() is not null
       and c.rarity_id in (select top.id from top)
     order by bo.opened_at desc
     limit least(greatest(coalesce(p_limit, 12), 1), 50)
  )
  select x.opened_at, x.player_id, x.username, x.nickname, x.avatar_url,
         x.id,
         case when x.owned then x.character_id end,
         x.booster_id,
         case when x.owned then x.name end,
         case when x.owned then x.title end,
         x.rarity_id,
         case when x.owned then x.image_path end
    from pulls x
   order by x.opened_at desc
$$;

revoke execute on function public.recent_big_pulls(int) from public, anon;
grant execute on function public.recent_big_pulls(int) to authenticated;

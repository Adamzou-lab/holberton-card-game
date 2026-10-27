-- Recyclage par rareté : le joueur choisit les raretés dont il recycle les doublons. Les règles
-- ne changent pas : un exemplaire libre de chaque carte est gardé, une carte engagée dans une
-- offre d'échange en cours ne se recycle pas.

drop function public.recycle_duplicates(uuid);
drop function public.recycle_preview(uuid);
drop function private.spare_copies(uuid, uuid);

-- p_rarity_ids vide (null) : toutes les raretés.
create function private.spare_copies(p_uid uuid, p_card_id uuid, p_rarity_ids text[] default null)
returns table (user_card_id uuid, rarity_id text, coins int)
language sql
stable
set search_path = ''
as $$
  with mine as (
    select uc.id, uc.card_id, uc.obtained_at,
           exists (
             select 1
               from public.trade_items ti
               join public.trades t on t.id = ti.trade_id
              where ti.user_card_id = uc.id and t.status = 'pending'
           ) as locked
      from public.user_cards uc
     where uc.owner_id = p_uid
       and (p_card_id is null or uc.card_id = p_card_id)
  ),
  ranked as (
    -- Le premier exemplaire libre (le plus ancien) est celui qu'on garde.
    select m.*, row_number() over (partition by m.card_id order by m.locked, m.obtained_at, m.id) as rn
      from mine m
  )
  select k.id, r.id, r.recycle_value
    from ranked k
    join public.cards c on c.id = k.card_id
    join public.rarities r on r.id = c.rarity_id
   where not k.locked and k.rn > 1
     and (p_rarity_ids is null or r.id = any (p_rarity_ids))
$$;

revoke execute on function private.spare_copies(uuid, uuid, text[]) from public, anon, authenticated;

-- Aperçu global (ou d'une carte) : combien de doublons recyclables et combien d'Hippo Coins.
create function public.recycle_preview(p_card_id uuid default null)
returns table (copies int, coins int)
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::int, coalesce(sum(s.coins), 0)::int
    from private.spare_copies(auth.uid(), p_card_id) s
   where auth.uid() is not null
$$;

-- Aperçu par rareté, pour la fenêtre de recyclage : seules les raretés qui ont des doublons.
create function public.recycle_preview_by_rarity()
returns table (rarity_id text, copies int, coins int)
language sql
stable
security definer
set search_path = ''
as $$
  select s.rarity_id, count(*)::int, coalesce(sum(s.coins), 0)::int
    from private.spare_copies(auth.uid(), null) s
   where auth.uid() is not null
   group by s.rarity_id
$$;

-- Recycle les doublons d'une carte (ou de toutes si p_card_id est vide), limités aux raretés
-- choisies (toutes si p_rarity_ids est vide).
create function public.recycle_duplicates(p_card_id uuid default null, p_rarity_ids text[] default null)
returns table (copies int, coins int)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_ids uuid[];
  v_copies int;
  v_coins int;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;

  -- Verrous : le profil (deux recyclages ne comptent pas deux fois), puis les exemplaires du
  -- joueur, dans le même ordre que les échanges, pour qu'aucun ne change de main pendant le calcul.
  perform 1 from public.profiles p where p.id = v_uid for update;
  perform 1 from public.user_cards uc where uc.owner_id = v_uid order by uc.id for update;

  select coalesce(array_agg(s.user_card_id), '{}')
    into v_ids
    from private.spare_copies(v_uid, p_card_id, p_rarity_ids) s;

  -- Seuls les exemplaires réellement supprimés (toujours au joueur) rapportent des Hippo Coins.
  with gone as (
    delete from public.user_cards uc
     where uc.id = any (v_ids) and uc.owner_id = v_uid
    returning uc.card_id
  )
  select count(*)::int, coalesce(sum(r.recycle_value), 0)::int
    into v_copies, v_coins
    from gone g
    join public.cards c on c.id = g.card_id
    join public.rarities r on r.id = c.rarity_id;

  update public.profiles p set hippo_coins = p.hippo_coins + v_coins where p.id = v_uid;

  copies := v_copies;
  coins := v_coins;
  return next;
end
$$;

revoke execute on function
  public.recycle_preview(uuid),
  public.recycle_preview_by_rarity(),
  public.recycle_duplicates(uuid, text[])
from public, anon;
grant execute on function
  public.recycle_preview(uuid),
  public.recycle_preview_by_rarity(),
  public.recycle_duplicates(uuid, text[])
to authenticated;

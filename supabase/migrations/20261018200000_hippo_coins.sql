-- Hippo Coins : on recycle ses doublons en monnaie (personnelle, non échangeable) pour acheter
-- des boosters en plus du booster gratuit. Un booster acheté ne touche pas au délai de 5 h.

alter table public.profiles
  add column hippo_coins int not null default 0 check (hippo_coins >= 0);

alter table public.rarities
  add column recycle_value int not null default 10 check (recycle_value between 0 and 100000);

-- Valeurs de départ selon le rang de la rareté : 5, 15, 40, 120, 400 (puis 1000).
with ranked as (
  select r.id, row_number() over (order by r.sort_order) as rn from public.rarities r
)
update public.rarities r
   set recycle_value = (array[5, 15, 40, 120, 400, 1000])[least(ranked.rn, 6)]
  from ranked
 where ranked.id = r.id;

alter table public.game_settings
  add column booster_price int not null default 100 check (booster_price between 1 and 100000);

-- Les tirages gardent les cartes tirées : le fil des gros tirages ne dépend plus des exemplaires,
-- qui peuvent être échangés ou recyclés.
alter table public.booster_openings
  add column card_ids uuid[] not null default '{}';
update public.booster_openings bo
   set card_ids = coalesce((
     select array_agg(uc.card_id order by u.n)
       from unnest(bo.user_card_ids) with ordinality as u (user_card_id, n)
       join public.user_cards uc on uc.id = u.user_card_id
   ), '{}');

-- ---------------------------------------------------------------------------
-- Tirage d'un booster, commun au booster gratuit et aux boosters achetés.
-- Schéma privé : pas appelable par les joueurs, seulement par les fonctions ci-dessous.
-- ---------------------------------------------------------------------------

create schema if not exists private;
revoke all on schema private from public;

create function private.draw_booster(p_uid uuid, p_booster text)
returns table (
  user_card_id uuid,
  card_id uuid,
  character_id uuid,
  booster_id text,
  name text,
  title text,
  subtitle text,
  rarity_id text,
  image_path text,
  stat_1 smallint,
  stat_2 smallint,
  is_new boolean,
  is_new_character boolean
)
language plpgsql
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_settings public.game_settings;
  v_profile public.profiles;
  v_rarity text;
  v_top text;
  v_got_top boolean := false;
  v_card public.cards;
  v_new_id uuid;
  v_ids uuid[] := '{}';
  v_card_ids uuid[] := '{}';
begin
  select * into v_settings from public.game_settings;
  select * into v_profile from public.profiles p where p.id = p_uid for update;

  -- Rareté la plus haute que ce booster peut donner.
  select r.id into v_top
    from public.rarities r
   where exists (
     select 1 from public.cards c
      where c.rarity_id = r.id and c.is_active and c.booster_id = p_booster
   )
   order by r.sort_order desc
   limit 1;

  for i in 1..v_settings.booster_size loop
    if i = v_settings.booster_size
       and not v_got_top
       and v_settings.pity_threshold > 0
       and v_profile.pity_counter + 1 >= v_settings.pity_threshold then
      -- Garantie atteinte : la dernière carte est de la rareté la plus haute du booster.
      v_rarity := v_top;
    else
      select r.id into v_rarity
        from public.rarities r
       where exists (
         select 1 from public.cards c
          where c.rarity_id = r.id and c.is_active and c.booster_id = p_booster
       )
       order by -ln(1 - random()) / r.drop_weight
       limit 1;
    end if;
    if v_rarity = v_top then
      v_got_top := true;
    end if;

    select * into v_card
      from public.cards c
     where c.rarity_id = v_rarity and c.is_active and c.booster_id = p_booster
     order by random()
     limit 1;

    is_new := not exists (
      select 1 from public.user_cards uc where uc.owner_id = p_uid and uc.card_id = v_card.id
    );
    is_new_character := not exists (
      select 1
        from public.user_cards uc
        join public.cards c on c.id = uc.card_id
       where uc.owner_id = p_uid and c.character_id = v_card.character_id
    );

    insert into public.user_cards (owner_id, card_id, obtained_via)
    values (p_uid, v_card.id, 'booster')
    returning id into v_new_id;

    v_ids := v_ids || v_new_id;
    v_card_ids := v_card_ids || v_card.id;
    user_card_id := v_new_id;
    card_id := v_card.id;
    character_id := v_card.character_id;
    booster_id := v_card.booster_id;
    name := v_card.name;
    title := v_card.title;
    subtitle := v_card.subtitle;
    rarity_id := v_card.rarity_id;
    image_path := v_card.image_path;
    stat_1 := v_card.stat_1;
    stat_2 := v_card.stat_2;
    return next;
  end loop;

  update public.profiles p
     set boosters_opened = p.boosters_opened + 1,
         pity_counter = case when v_got_top then 0 else p.pity_counter + 1 end
   where p.id = p_uid;

  insert into public.booster_openings (user_id, user_card_ids, card_ids, booster_id)
  values (p_uid, v_ids, v_card_ids, p_booster);
end
$$;

revoke execute on function private.draw_booster(uuid, text) from public, anon, authenticated;

-- Vérifie qu'un booster peut s'ouvrir (actif et avec des cartes en jeu).
create function private.check_booster(p_booster text)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if not exists (select 1 from public.boosters b where b.id = p_booster and b.is_active) then
    raise exception 'Booster indisponible' using errcode = 'P0001', hint = 'unknown_booster';
  end if;
  if not exists (
    select 1 from public.cards c where c.is_active and c.booster_id = p_booster
  ) then
    raise exception 'Aucune carte disponible' using errcode = 'P0001', hint = 'empty_catalog';
  end if;
end
$$;

revoke execute on function private.check_booster(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Booster gratuit (avec délai) et boosters achetés (sans délai)
-- ---------------------------------------------------------------------------

drop function public.open_booster(text);
create function public.open_booster(p_booster text default 'holberton')
returns table (
  user_card_id uuid,
  card_id uuid,
  character_id uuid,
  booster_id text,
  name text,
  title text,
  subtitle text,
  rarity_id text,
  image_path text,
  stat_1 smallint,
  stat_2 smallint,
  is_new boolean,
  is_new_character boolean
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_cooldown interval;
  v_last timestamptz;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;
  perform private.check_booster(p_booster);

  select g.booster_cooldown into v_cooldown from public.game_settings g;
  select p.last_booster_at into v_last from public.profiles p where p.id = v_uid for update;
  if not found then
    raise exception 'Profil introuvable' using errcode = 'P0002';
  end if;
  if v_last is not null and v_last + v_cooldown > now() then
    raise exception 'Prochain booster disponible à %', v_last + v_cooldown
      using errcode = 'P0001', hint = 'cooldown';
  end if;

  return query select * from private.draw_booster(v_uid, p_booster);

  update public.profiles p set last_booster_at = now() where p.id = v_uid;
end
$$;

create function public.buy_boosters(p_booster text, p_count int default 1)
returns table (
  pack int,
  user_card_id uuid,
  card_id uuid,
  character_id uuid,
  booster_id text,
  name text,
  title text,
  subtitle text,
  rarity_id text,
  image_path text,
  stat_1 smallint,
  stat_2 smallint,
  is_new boolean,
  is_new_character boolean
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_cost int;
  v_coins int;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;
  if p_count is null or p_count < 1 or p_count > 5 then
    raise exception 'Entre 1 et 5 boosters à la fois' using errcode = 'P0001', hint = 'bad_count';
  end if;
  perform private.check_booster(p_booster);

  select g.booster_price * p_count into v_cost from public.game_settings g;
  select p.hippo_coins into v_coins from public.profiles p where p.id = v_uid for update;
  if not found then
    raise exception 'Profil introuvable' using errcode = 'P0002';
  end if;
  if v_coins < v_cost then
    raise exception 'Pas assez d''Hippo Coins' using errcode = 'P0001', hint = 'not_enough_coins';
  end if;

  update public.profiles p set hippo_coins = p.hippo_coins - v_cost where p.id = v_uid;

  for i in 1..p_count loop
    return query select i, d.* from private.draw_booster(v_uid, p_booster) d;
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- Recyclage des doublons : on garde toujours un exemplaire libre de chaque carte, et une carte
-- engagée dans une offre d'échange en cours ne se recycle pas.
-- ---------------------------------------------------------------------------

create function private.spare_copies(p_uid uuid, p_card_id uuid)
returns table (user_card_id uuid, coins int)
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
  select k.id, r.recycle_value
    from ranked k
    join public.cards c on c.id = k.card_id
    join public.rarities r on r.id = c.rarity_id
   where not k.locked and k.rn > 1
$$;

revoke execute on function private.spare_copies(uuid, uuid) from public, anon, authenticated;

-- Aperçu : combien de doublons recyclables et combien d'Hippo Coins ils rapportent.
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

-- Recycle les doublons d'une carte (ou de toutes si p_card_id est vide).
create function public.recycle_duplicates(p_card_id uuid default null)
returns table (copies int, coins int)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_ids uuid[];
  v_coins int;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;

  -- Verrou sur le profil : deux recyclages simultanés ne comptent pas deux fois.
  perform 1 from public.profiles p where p.id = v_uid for update;

  select coalesce(array_agg(s.user_card_id), '{}'), coalesce(sum(s.coins), 0)
    into v_ids, v_coins
    from private.spare_copies(v_uid, p_card_id) s;

  delete from public.user_cards uc where uc.id = any (v_ids);
  update public.profiles p set hippo_coins = p.hippo_coins + v_coins where p.id = v_uid;

  copies := coalesce(array_length(v_ids, 1), 0);
  coins := v_coins;
  return next;
end
$$;

-- Le fil des gros tirages lit les cartes tirées, même recyclées ou échangées depuis.
drop function public.recent_big_pulls(int);
create function public.recent_big_pulls(p_limit int default 12)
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
  )
  select bo.opened_at, p.id, p.username, p.nickname, p.avatar_url,
         c.id, c.character_id, c.booster_id, c.name, c.title, c.rarity_id, c.image_path
    from public.booster_openings bo
    cross join lateral unnest(bo.card_ids) as u (card_id)
    join public.cards c on c.id = u.card_id
    join public.profiles p on p.id = bo.user_id
   where auth.uid() is not null
     and c.rarity_id in (select top.id from top)
   order by bo.opened_at desc
   limit least(greatest(coalesce(p_limit, 12), 1), 50)
$$;

revoke execute on function
  public.open_booster(text),
  public.buy_boosters(text, int),
  public.recycle_preview(uuid),
  public.recycle_duplicates(uuid),
  public.recent_big_pulls(int)
from public, anon;
grant execute on function
  public.open_booster(text),
  public.buy_boosters(text, int),
  public.recycle_preview(uuid),
  public.recycle_duplicates(uuid),
  public.recent_big_pulls(int)
to authenticated;

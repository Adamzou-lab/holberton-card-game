-- Événements : annonces affichées aux joueurs (avec un cadeau éventuel, récupérable une fois),
-- boosters offerts (sans délai et sans Hippo Coins), et événements de taux (une rareté plus
-- fréquente pendant une période, par exemple les Mythiques ×5 le week-end).

-- ---------------------------------------------------------------------------
-- Boosters offerts
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column gift_boosters int not null default 0 check (gift_boosters between 0 and 1000);

-- ---------------------------------------------------------------------------
-- Annonces
-- ---------------------------------------------------------------------------

create table public.announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 1 and 80),
  body text not null default '' check (length(body) <= 600),
  gift_boosters int not null default 0 check (gift_boosters between 0 and 10),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  check (ends_at is null or ends_at > starts_at)
);
create index announcements_active_idx on public.announcements (starts_at, ends_at);

create table public.announcement_claims (
  announcement_id uuid not null references public.announcements (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  claimed_at timestamptz not null default now(),
  primary key (announcement_id, user_id)
);

alter table public.announcements enable row level security;
alter table public.announcement_claims enable row level security;

create policy "annonces en cours lisibles" on public.announcements
  for select to authenticated
  using (
    public.is_admin()
    or (starts_at <= now() and (ends_at is null or ends_at > now()))
  );
create policy "annonces gérées par l'admin" on public.announcements
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "cadeaux récupérés lisibles par leur joueur" on public.announcement_claims
  for select to authenticated using (user_id = (select auth.uid()) or public.is_admin());

-- Les nouvelles annonces arrivent en direct chez les joueurs qui ont le site ouvert.
alter publication supabase_realtime add table public.announcements;

-- Récupère le cadeau d'une annonce en cours, une seule fois par joueur.
create function public.claim_announcement(p_id uuid)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_gift int;
  v_total int;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;
  select a.gift_boosters into v_gift
    from public.announcements a
   where a.id = p_id and a.starts_at <= now() and (a.ends_at is null or a.ends_at > now());
  if not found or v_gift <= 0 then
    raise exception 'Ce cadeau n''est plus disponible' using errcode = 'P0001', hint = 'no_gift';
  end if;
  insert into public.announcement_claims (announcement_id, user_id)
  values (p_id, v_uid)
  on conflict do nothing;
  if not found then
    raise exception 'Tu as déjà récupéré ce cadeau' using errcode = 'P0001', hint = 'already_claimed';
  end if;
  update public.profiles p set gift_boosters = p.gift_boosters + v_gift
   where p.id = v_uid
  returning p.gift_boosters into v_total;
  return v_total;
end
$$;

-- ---------------------------------------------------------------------------
-- Événements de taux
-- ---------------------------------------------------------------------------

create table public.rate_events (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 80),
  rarity_id text not null references public.rarities (id) on update cascade on delete cascade,
  multiplier numeric not null check (multiplier > 0 and multiplier <= 100),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);

alter table public.rate_events enable row level security;
create policy "événements de taux lisibles" on public.rate_events
  for select to authenticated using (true);
create policy "événements de taux gérés par l'admin" on public.rate_events
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Multiplicateur en cours pour une rareté (1 hors événement ; plusieurs événements se cumulent).
create function private.rate_multiplier(p_rarity text)
returns numeric
language sql
stable
set search_path = ''
as $$
  select coalesce(round(exp(sum(ln(e.multiplier))), 6), 1)
    from public.rate_events e
   where e.rarity_id = p_rarity and e.starts_at <= now() and e.ends_at > now()
$$;

revoke execute on function private.rate_multiplier(text) from public, anon, authenticated;

create or replace function private.draw_booster(p_uid uuid, p_booster text)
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
  v_global_top text;
  v_got_top boolean := false;
  v_got_global boolean := false;
  v_pity boolean;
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

  -- Rareté la plus haute du jeu : c'est elle qui remet le compteur de la garantie à zéro.
  select r.id into v_global_top
    from public.rarities r
   where exists (select 1 from public.cards c where c.rarity_id = r.id and c.is_active)
   order by r.sort_order desc
   limit 1;

  -- La garantie s'applique à ce booster : il donnera sa rareté la plus haute, puis le compteur repart.
  v_pity := v_settings.pity_threshold > 0
            and v_profile.pity_counter + 1 >= v_settings.pity_threshold;

  for i in 1..v_settings.booster_size loop
    if i = v_settings.booster_size and v_pity and not v_got_top then
      v_rarity := v_top;
    else
      select r.id into v_rarity
        from public.rarities r
       where exists (
         select 1 from public.cards c
          where c.rarity_id = r.id and c.is_active and c.booster_id = p_booster
       )
       -- Les événements (Mythiques ×5 le week-end par exemple) multiplient le poids de la rareté.
       order by -ln(1 - random()) / (r.drop_weight * private.rate_multiplier(r.id))
       limit 1;
    end if;
    if v_rarity = v_top then
      v_got_top := true;
    end if;
    if v_rarity = v_global_top then
      v_got_global := true;
    end if;

    select * into v_card
      from public.cards c
     where c.rarity_id = v_rarity and c.is_active and c.booster_id = p_booster
     order by random()
     limit 1;
    if v_card.id is null then
      raise exception 'Aucune carte disponible' using errcode = 'P0001', hint = 'empty_catalog';
    end if;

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
         pity_counter = case when v_got_global or v_pity then 0 else p.pity_counter + 1 end
   where p.id = p_uid;

  insert into public.booster_openings (user_id, user_card_ids, card_ids, booster_id)
  values (p_uid, v_ids, v_card_ids, p_booster);
end
$$;

revoke execute on function private.draw_booster(uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Ouvrir un booster offert : sans délai et sans Hippo Coins
-- ---------------------------------------------------------------------------

create function public.open_gift_booster(p_booster text default 'holberton')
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
  v_gifts int;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;
  perform private.check_booster(p_booster);
  select p.gift_boosters into v_gifts from public.profiles p where p.id = v_uid for update;
  if not found then
    raise exception 'Profil introuvable' using errcode = 'P0002';
  end if;
  if v_gifts <= 0 then
    raise exception 'Tu n''as pas de booster offert' using errcode = 'P0001', hint = 'no_gift';
  end if;
  update public.profiles p set gift_boosters = p.gift_boosters - 1 where p.id = v_uid;
  return query select * from private.draw_booster(v_uid, p_booster);
end
$$;

revoke execute on function
  public.claim_announcement(uuid),
  public.open_gift_booster(text)
from public, anon;
grant execute on function
  public.claim_announcement(uuid),
  public.open_gift_booster(text)
to authenticated;

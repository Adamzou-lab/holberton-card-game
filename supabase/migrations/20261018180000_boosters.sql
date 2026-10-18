-- Boosters à thème : chaque carte appartient à un booster, qui ne tire que dans ses propres cartes.
-- Le délai et la garantie restent communs à tous les boosters. Les cartes d'un booster secret
-- (Mystère) restent cachées des joueurs tant que personne ne les a tirées.

create table public.boosters (
  id text primary key check (id ~ '^[a-z0-9-]{1,40}$'),
  name text not null check (length(trim(name)) between 1 and 40),
  color text not null check (color ~ '^#[0-9a-fA-F]{6}$'),
  tagline text check (length(tagline) <= 120),
  is_secret boolean not null default false,
  is_active boolean not null default true,
  sort_order int not null default 0
);

insert into public.boosters (id, name, color, tagline, is_secret, sort_order) values
  ('holberton', 'Holberton', '#e1003c', 'Le booster de l''école', false, 1),
  ('randonnee', 'Randonnée', '#1e9e57', 'Les cartes de la randonnée', false, 2),
  ('five', 'Five', '#2f6bff', 'Les cartes du Five', false, 3),
  ('mystere', 'Mystère', '#8b3dff', 'Personne ne sait ce qu''il contient', true, 4);

alter table public.cards
  add column booster_id text not null default 'holberton'
    references public.boosters (id) on update cascade on delete restrict;
create index cards_booster_active_idx on public.cards (booster_id, rarity_id) where is_active;

-- Une carte par rareté et par booster : Adam peut avoir une Commune Holberton et une Commune Randonnée.
drop index public.cards_character_rarity_key;
create unique index cards_character_booster_rarity_key
  on public.cards (character_id, booster_id, rarity_id);

alter table public.booster_openings
  add column booster_id text references public.boosters (id) on update cascade on delete set null;

alter table public.boosters enable row level security;
create policy "boosters lisibles" on public.boosters
  for select to authenticated using (true);
create policy "boosters gérés par l'admin" on public.boosters
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Les cartes d'un booster secret ne sont visibles qu'une fois tirées par quelqu'un.
drop policy "cartes lisibles" on public.cards;
create policy "cartes lisibles" on public.cards
  for select to authenticated
  using (
    public.is_admin()
    or exists (select 1 from public.user_cards uc where uc.card_id = cards.id)
    or (
      is_active
      and not exists (
        select 1 from public.boosters b where b.id = cards.booster_id and b.is_secret
      )
    )
  );

-- ---------------------------------------------------------------------------
-- Liste des boosters pour les joueurs : disponibles ou non, et raretés qu'ils peuvent donner.
-- Pour un booster secret, rien n'est révélé de son contenu.
-- ---------------------------------------------------------------------------

create function public.booster_list()
returns table (
  id text,
  name text,
  color text,
  tagline text,
  is_secret boolean,
  is_active boolean,
  sort_order int,
  available boolean,
  card_count int,
  rarity_ids text[]
)
language sql
stable
security definer
set search_path = ''
as $$
  select b.id, b.name, b.color, b.tagline, b.is_secret, b.is_active, b.sort_order,
         b.is_active and exists (
           select 1 from public.cards c where c.booster_id = b.id and c.is_active
         ),
         case when b.is_secret then null else (
           select count(*)::int from public.cards c where c.booster_id = b.id and c.is_active
         ) end,
         case when b.is_secret then null else (
           select coalesce(array_agg(r.id order by r.sort_order), '{}')
             from public.rarities r
            where exists (
              select 1 from public.cards c
               where c.booster_id = b.id and c.rarity_id = r.id and c.is_active
            )
         ) end
    from public.boosters b
   where auth.uid() is not null
   order by b.sort_order, b.name
$$;

-- ---------------------------------------------------------------------------
-- Tirage dans un booster choisi
-- ---------------------------------------------------------------------------

drop function public.open_booster();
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
  v_settings public.game_settings;
  v_profile public.profiles;
  v_booster public.boosters;
  v_rarity text;
  v_top text;
  v_got_top boolean := false;
  v_card public.cards;
  v_new_id uuid;
  v_ids uuid[] := '{}';
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;

  select * into v_booster from public.boosters b where b.id = p_booster;
  if not found or not v_booster.is_active then
    raise exception 'Booster indisponible' using errcode = 'P0001', hint = 'unknown_booster';
  end if;

  select * into v_settings from public.game_settings;

  select * into v_profile from public.profiles p where p.id = v_uid for update;
  if not found then
    raise exception 'Profil introuvable' using errcode = 'P0002';
  end if;

  if v_profile.last_booster_at is not null
     and v_profile.last_booster_at + v_settings.booster_cooldown > now() then
    raise exception 'Prochain booster disponible à %',
      v_profile.last_booster_at + v_settings.booster_cooldown
      using errcode = 'P0001', hint = 'cooldown';
  end if;

  if not exists (
    select 1 from public.cards c where c.is_active and c.booster_id = v_booster.id
  ) then
    raise exception 'Aucune carte disponible' using errcode = 'P0001', hint = 'empty_catalog';
  end if;

  -- Rareté la plus haute que ce booster peut donner.
  select r.id into v_top
    from public.rarities r
   where exists (
     select 1 from public.cards c
      where c.rarity_id = r.id and c.is_active and c.booster_id = v_booster.id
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
          where c.rarity_id = r.id and c.is_active and c.booster_id = v_booster.id
       )
       order by -ln(1 - random()) / r.drop_weight
       limit 1;
    end if;
    if v_rarity = v_top then
      v_got_top := true;
    end if;

    select * into v_card
      from public.cards c
     where c.rarity_id = v_rarity and c.is_active and c.booster_id = v_booster.id
     order by random()
     limit 1;

    is_new := not exists (
      select 1 from public.user_cards uc where uc.owner_id = v_uid and uc.card_id = v_card.id
    );
    is_new_character := not exists (
      select 1
        from public.user_cards uc
        join public.cards c on c.id = uc.card_id
       where uc.owner_id = v_uid and c.character_id = v_card.character_id
    );

    insert into public.user_cards (owner_id, card_id, obtained_via)
    values (v_uid, v_card.id, 'booster')
    returning id into v_new_id;

    v_ids := v_ids || v_new_id;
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
     set last_booster_at = now(),
         boosters_opened = p.boosters_opened + 1,
         pity_counter = case when v_got_top then 0 else p.pity_counter + 1 end
   where p.id = v_uid;

  insert into public.booster_openings (user_id, user_card_ids, booster_id)
  values (v_uid, v_ids, v_booster.id);
end
$$;

-- Le fil des gros tirages indique aussi le booster d'où vient la carte.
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
    cross join lateral unnest(bo.user_card_ids) as u (user_card_id)
    join public.user_cards uc on uc.id = u.user_card_id
    join public.cards c on c.id = uc.card_id
    join public.profiles p on p.id = bo.user_id
   where auth.uid() is not null
     and c.rarity_id in (select top.id from top)
   order by bo.opened_at desc
   limit least(greatest(coalesce(p_limit, 12), 1), 50)
$$;

revoke execute on function
  public.booster_list(),
  public.open_booster(text),
  public.recent_big_pulls(int)
from public, anon;
grant execute on function
  public.booster_list(),
  public.open_booster(text),
  public.recent_big_pulls(int)
to authenticated;

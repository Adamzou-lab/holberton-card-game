-- Personnages et versions de cartes.
-- Un personnage (étudiant, staff, invité) existe en plusieurs cartes : au plus une par rareté,
-- chacune avec sa propre photo et son propre titre. Le nom de la carte et sa ligne du bas
-- (promo, ou à défaut la catégorie) viennent toujours du personnage.

create table public.character_categories (
  id text primary key check (id ~ '^[a-z0-9-]{1,40}$'),
  name text not null check (length(trim(name)) between 1 and 40),
  sort_order int not null default 0
);

insert into public.character_categories (id, name, sort_order) values
  ('etudiant', 'Étudiant', 1),
  ('staff', 'Staff', 2),
  ('invite', 'Invité', 3);

create table public.characters (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 80),
  category_id text not null default 'etudiant'
    references public.character_categories (id) on update cascade,
  promo text check (length(promo) <= 120),
  created_at timestamptz not null default now()
);
create unique index characters_name_key on public.characters (lower(name));

-- Supprimer un personnage ne doit jamais effacer des cartes (ni les exemplaires des joueurs).
alter table public.cards
  add column character_id uuid references public.characters (id) on delete restrict,
  add column title text check (length(title) <= 60);

-- Cartes existantes : un personnage par nom de carte.
insert into public.characters (name, promo)
select distinct on (lower(c.name)) c.name, c.subtitle
  from public.cards c
 order by lower(c.name), c.created_at;
update public.cards c
   set character_id = ch.id
  from public.characters ch
 where lower(ch.name) = lower(c.name);

alter table public.cards alter column character_id set not null;
create unique index cards_character_rarity_key on public.cards (character_id, rarity_id);
create index cards_character_idx on public.cards (character_id);

-- ---------------------------------------------------------------------------
-- Synchronisation du nom et de la ligne du bas des cartes
-- ---------------------------------------------------------------------------

create function public.sync_card_from_character()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  select ch.name, coalesce(nullif(trim(ch.promo), ''), cat.name)
    into new.name, new.subtitle
    from public.characters ch
    join public.character_categories cat on cat.id = ch.category_id
   where ch.id = new.character_id;
  return new;
end
$$;

create trigger cards_sync_character
  before insert or update of character_id, name, subtitle on public.cards
  for each row execute function public.sync_card_from_character();

create function public.sync_character_to_cards()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Le déclencheur des cartes recalcule le nom et la ligne du bas.
  update public.cards c set name = new.name where c.character_id = new.id;
  return new;
end
$$;

create trigger characters_sync_cards
  after update of name, promo, category_id on public.characters
  for each row execute function public.sync_character_to_cards();

create function public.sync_category_to_cards()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.cards c
     set subtitle = new.name
    from public.characters ch
   where ch.id = c.character_id and ch.category_id = new.id;
  return new;
end
$$;

create trigger categories_sync_cards
  after update of name on public.character_categories
  for each row execute function public.sync_category_to_cards();

revoke execute on function
  public.sync_card_from_character(),
  public.sync_character_to_cards(),
  public.sync_category_to_cards()
from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Droits : lecture pour les joueurs, écriture pour l'admin
-- ---------------------------------------------------------------------------

alter table public.character_categories enable row level security;
alter table public.characters enable row level security;

create policy "catégories lisibles" on public.character_categories
  for select to authenticated using (true);
create policy "catégories gérées par l'admin" on public.character_categories
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Un personnage n'est visible des joueurs que s'il a au moins une carte qu'ils peuvent voir
-- (en jeu, ou possédée par quelqu'un) : ceux qui n'ont que des brouillons restent secrets.
create policy "personnages lisibles" on public.characters
  for select to authenticated
  using (
    public.is_admin()
    or exists (select 1 from public.cards c where c.character_id = characters.id)
  );
create policy "personnages gérés par l'admin" on public.characters
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------------------------------------------------------------------------
-- Tirage : renvoie aussi le titre, les stats et si le personnage est nouveau pour le joueur
-- ---------------------------------------------------------------------------

drop function public.open_booster();
create function public.open_booster()
returns table (
  user_card_id uuid,
  card_id uuid,
  character_id uuid,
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

  if not exists (select 1 from public.cards c where c.is_active) then
    raise exception 'Aucune carte disponible' using errcode = 'P0001', hint = 'empty_catalog';
  end if;

  -- Rareté la plus haute qui peut sortir (au moins une carte active).
  select r.id into v_top
    from public.rarities r
   where exists (select 1 from public.cards c where c.rarity_id = r.id and c.is_active)
   order by r.sort_order desc
   limit 1;

  for i in 1..v_settings.booster_size loop
    if i = v_settings.booster_size
       and not v_got_top
       and v_settings.pity_threshold > 0
       and v_profile.pity_counter + 1 >= v_settings.pity_threshold then
      -- Garantie atteinte : la dernière carte est de la rareté la plus haute.
      v_rarity := v_top;
    else
      select r.id into v_rarity
        from public.rarities r
       where exists (select 1 from public.cards c where c.rarity_id = r.id and c.is_active)
       order by -ln(1 - random()) / r.drop_weight
       limit 1;
    end if;
    if v_rarity = v_top then
      v_got_top := true;
    end if;

    select * into v_card
      from public.cards c
     where c.rarity_id = v_rarity and c.is_active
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

  insert into public.booster_openings (user_id, user_card_ids) values (v_uid, v_ids);
end
$$;

revoke execute on function public.open_booster() from public, anon;
grant execute on function public.open_booster() to authenticated;

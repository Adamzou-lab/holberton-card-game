-- Holberton's Card Game : schéma initial.
--
-- Principe : le serveur décide. Le navigateur ne fait que lire (selon les règles RLS) ;
-- les tirages et les échanges passent uniquement par les fonctions SQL ci-dessous.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

-- Réglages du jeu, une seule ligne.
create table public.game_settings (
  id boolean primary key default true check (id),
  booster_size int not null default 5 check (booster_size between 1 and 10),
  booster_cooldown interval not null default interval '1 hour' check (booster_cooldown >= interval '0'),
  max_trade_items int not null default 10 check (max_trade_items between 1 and 50)
);
insert into public.game_settings default values;

-- Raretés choisies par l'admin. drop_weight est un poids relatif :
-- une rareté de poids 60 sort 60 fois plus souvent qu'une rareté de poids 1.
create table public.rarities (
  id text primary key check (id ~ '^[a-z0-9-]+$'),
  name text not null,
  color text not null default '#9ca3af' check (color ~ '^#[0-9a-fA-F]{6}$'),
  drop_weight numeric not null check (drop_weight > 0),
  sort_order int not null default 0
);

-- Catalogue des cartes, créé par l'admin.
create table public.cards (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(name) between 1 and 80),
  subtitle text check (length(subtitle) <= 120),
  description text check (length(description) <= 1000),
  rarity_id text not null references public.rarities (id) on update cascade,
  image_path text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create index cards_rarity_active_idx on public.cards (rarity_id) where is_active;

-- Un profil par compte, créé automatiquement à la première connexion Discord.
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null,
  avatar_url text,
  is_admin boolean not null default false,
  last_booster_at timestamptz,
  boosters_opened int not null default 0,
  created_at timestamptz not null default now()
);

-- Chaque exemplaire possédé est une ligne : c'est ce qui s'échange.
create table public.user_cards (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles (id) on delete cascade,
  card_id uuid not null references public.cards (id) on delete cascade,
  obtained_via text not null check (obtained_via in ('booster', 'trade', 'admin')),
  obtained_at timestamptz not null default now()
);
create index user_cards_owner_idx on public.user_cards (owner_id);
create index user_cards_card_idx on public.user_cards (card_id);

create table public.booster_openings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  opened_at timestamptz not null default now(),
  user_card_ids uuid[] not null
);
create index booster_openings_user_idx on public.booster_openings (user_id, opened_at desc);

create table public.trades (
  id uuid primary key default gen_random_uuid(),
  proposer_id uuid not null references public.profiles (id) on delete cascade,
  recipient_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined', 'cancelled', 'invalid')),
  -- Nombre d'exemplaires au moment de la proposition : si l'un disparaît, l'échange devient invalide.
  item_count int not null check (item_count > 0),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  check (proposer_id <> recipient_id)
);
create index trades_proposer_idx on public.trades (proposer_id, status);
create index trades_recipient_idx on public.trades (recipient_id, status);

create table public.trade_items (
  trade_id uuid not null references public.trades (id) on delete cascade,
  user_card_id uuid not null references public.user_cards (id) on delete cascade,
  side text not null check (side in ('offered', 'requested')),
  primary key (trade_id, user_card_id)
);
create index trade_items_card_idx on public.trade_items (user_card_id);

-- ---------------------------------------------------------------------------
-- Profils
-- ---------------------------------------------------------------------------

create function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select p.is_admin from public.profiles p where p.id = auth.uid()), false)
$$;

-- Discord fournit le pseudo et l'avatar dans les métadonnées du compte.
create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, username, avatar_url)
  values (
    new.id,
    left(coalesce(
      new.raw_user_meta_data -> 'custom_claims' ->> 'global_name',
      new.raw_user_meta_data ->> 'full_name',
      new.raw_user_meta_data ->> 'name',
      'Joueur'
    ), 40),
    new.raw_user_meta_data ->> 'avatar_url'
  );
  return new;
end
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Ouverture d'un booster
-- ---------------------------------------------------------------------------

create function public.open_booster()
returns table (
  user_card_id uuid,
  card_id uuid,
  name text,
  subtitle text,
  rarity_id text,
  image_path text,
  is_new boolean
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
  v_card public.cards;
  v_new_id uuid;
  v_ids uuid[] := '{}';
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;

  select * into v_settings from public.game_settings;

  -- Verrouille le profil : deux ouvertures simultanées ne peuvent pas passer toutes les deux.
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

  for i in 1..v_settings.booster_size loop
    -- Tirage pondéré : -ln(U)/poids suit une loi exponentielle de paramètre poids ;
    -- la plus petite valeur gagne avec une probabilité proportionnelle à son poids.
    -- Seules les raretés qui ont au moins une carte active participent.
    select r.id into v_rarity
      from public.rarities r
     where exists (select 1 from public.cards c where c.rarity_id = r.id and c.is_active)
     order by -ln(1 - random()) / r.drop_weight
     limit 1;

    select * into v_card
      from public.cards c
     where c.rarity_id = v_rarity and c.is_active
     order by random()
     limit 1;

    is_new := not exists (
      select 1 from public.user_cards uc where uc.owner_id = v_uid and uc.card_id = v_card.id
    );

    insert into public.user_cards (owner_id, card_id, obtained_via)
    values (v_uid, v_card.id, 'booster')
    returning id into v_new_id;

    v_ids := v_ids || v_new_id;
    user_card_id := v_new_id;
    card_id := v_card.id;
    name := v_card.name;
    subtitle := v_card.subtitle;
    rarity_id := v_card.rarity_id;
    image_path := v_card.image_path;
    return next;
  end loop;

  update public.profiles p
     set last_booster_at = now(), boosters_opened = p.boosters_opened + 1
   where p.id = v_uid;

  insert into public.booster_openings (user_id, user_card_ids) values (v_uid, v_ids);
end
$$;

-- ---------------------------------------------------------------------------
-- Échanges
-- ---------------------------------------------------------------------------

-- p_requested peut être vide : c'est alors un cadeau, que le destinataire doit accepter.
create function public.propose_trade(p_recipient uuid, p_offered uuid[], p_requested uuid[])
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_offered uuid[] := coalesce(p_offered, '{}');
  v_requested uuid[] := coalesce(p_requested, '{}');
  v_all uuid[];
  v_max int;
  v_trade uuid;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;
  if p_recipient is null or p_recipient = v_uid
     or not exists (select 1 from public.profiles p where p.id = p_recipient) then
    raise exception 'Destinataire invalide' using errcode = '22023';
  end if;

  v_all := v_offered || v_requested;
  select g.max_trade_items into v_max from public.game_settings g;

  if cardinality(v_offered) = 0 then
    raise exception 'Il faut proposer au moins une carte' using errcode = '22023';
  end if;
  if cardinality(v_all) > v_max then
    raise exception 'Trop de cartes dans l''échange (maximum %)', v_max using errcode = '22023';
  end if;
  if array_position(v_all, null) is not null
     or (select count(distinct x) from unnest(v_all) x) <> cardinality(v_all) then
    raise exception 'Liste de cartes invalide' using errcode = '22023';
  end if;
  if (select count(*) from public.user_cards uc
       where uc.id = any (v_offered) and uc.owner_id = v_uid) <> cardinality(v_offered) then
    raise exception 'Tu ne possèdes pas toutes les cartes proposées' using errcode = '22023';
  end if;
  if (select count(*) from public.user_cards uc
       where uc.id = any (v_requested) and uc.owner_id = p_recipient) <> cardinality(v_requested) then
    raise exception 'Le destinataire ne possède pas toutes les cartes demandées' using errcode = '22023';
  end if;

  insert into public.trades (proposer_id, recipient_id, item_count)
  values (v_uid, p_recipient, cardinality(v_all))
  returning id into v_trade;

  insert into public.trade_items (trade_id, user_card_id, side)
  select v_trade, x, 'offered' from unnest(v_offered) x
  union all
  select v_trade, x, 'requested' from unnest(v_requested) x;

  return v_trade;
end
$$;

-- Renvoie 'accepted', 'declined' ou 'invalid' (si une carte a changé de main entre-temps).
create function public.respond_trade(p_trade uuid, p_accept boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_trade public.trades;
  v_valid boolean;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;

  select * into v_trade from public.trades t where t.id = p_trade for update;
  if not found or v_trade.recipient_id <> v_uid then
    raise exception 'Échange introuvable' using errcode = 'P0002';
  end if;
  if v_trade.status <> 'pending' then
    raise exception 'Échange déjà traité' using errcode = 'P0001';
  end if;

  if not coalesce(p_accept, false) then
    update public.trades t set status = 'declined', resolved_at = now() where t.id = p_trade;
    return 'declined';
  end if;

  -- Verrouille les exemplaires, toujours dans le même ordre pour éviter les interblocages.
  perform 1
     from public.user_cards uc
    where uc.id in (select ti.user_card_id from public.trade_items ti where ti.trade_id = p_trade)
    order by uc.id
      for update;

  select count(*) = v_trade.item_count
         and coalesce(bool_and(
           case ti.side
             when 'offered' then uc.owner_id = v_trade.proposer_id
             else uc.owner_id = v_trade.recipient_id
           end), false)
    into v_valid
    from public.trade_items ti
    join public.user_cards uc on uc.id = ti.user_card_id
   where ti.trade_id = p_trade;

  if not v_valid then
    update public.trades t set status = 'invalid', resolved_at = now() where t.id = p_trade;
    return 'invalid';
  end if;

  update public.user_cards uc
     set owner_id = case ti.side when 'offered' then v_trade.recipient_id else v_trade.proposer_id end,
         obtained_via = 'trade',
         obtained_at = now()
    from public.trade_items ti
   where ti.trade_id = p_trade and ti.user_card_id = uc.id;

  update public.trades t set status = 'accepted', resolved_at = now() where t.id = p_trade;
  return 'accepted';
end
$$;

create function public.cancel_trade(p_trade uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.trades t
     set status = 'cancelled', resolved_at = now()
   where t.id = p_trade and t.proposer_id = auth.uid() and t.status = 'pending';
  if not found then
    raise exception 'Échange introuvable ou déjà traité' using errcode = 'P0002';
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Droits d'exécution : Supabase autorise par défaut anon sur les nouvelles fonctions.
-- ---------------------------------------------------------------------------

revoke execute on function
  public.is_admin(),
  public.open_booster(),
  public.propose_trade(uuid, uuid[], uuid[]),
  public.respond_trade(uuid, boolean),
  public.cancel_trade(uuid)
from public, anon;

grant execute on function
  public.is_admin(),
  public.open_booster(),
  public.propose_trade(uuid, uuid[], uuid[]),
  public.respond_trade(uuid, boolean),
  public.cancel_trade(uuid)
to authenticated;

revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Règles d'accès par ligne (RLS)
-- Aucune règle d'écriture pour les joueurs : tout passe par les fonctions ci-dessus.
-- ---------------------------------------------------------------------------

alter table public.game_settings enable row level security;
alter table public.rarities enable row level security;
alter table public.cards enable row level security;
alter table public.profiles enable row level security;
alter table public.user_cards enable row level security;
alter table public.booster_openings enable row level security;
alter table public.trades enable row level security;
alter table public.trade_items enable row level security;

create policy "réglages lisibles" on public.game_settings
  for select to authenticated using (true);
create policy "réglages modifiables par l'admin" on public.game_settings
  for update to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "raretés lisibles" on public.rarities
  for select to authenticated using (true);
create policy "raretés gérées par l'admin" on public.rarities
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "cartes lisibles" on public.cards
  for select to authenticated using (true);
create policy "cartes gérées par l'admin" on public.cards
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Les profils et collections sont visibles de tous les joueurs connectés : c'est ce qui permet d'échanger.
create policy "profils lisibles" on public.profiles
  for select to authenticated using (true);
create policy "profils modifiables par l'admin" on public.profiles
  for update to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "collections lisibles" on public.user_cards
  for select to authenticated using (true);

create policy "historique de boosters personnel" on public.booster_openings
  for select to authenticated using (user_id = (select auth.uid()));

create policy "échanges visibles des deux participants" on public.trades
  for select to authenticated
  using ((select auth.uid()) in (proposer_id, recipient_id));

create policy "contenu des échanges visible des participants" on public.trade_items
  for select to authenticated
  using (exists (
    select 1 from public.trades t
     where t.id = trade_id and (select auth.uid()) in (t.proposer_id, t.recipient_id)
  ));

-- ---------------------------------------------------------------------------
-- Images des cartes : bucket privé, lisible par les joueurs connectés, géré par l'admin.
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public)
values ('card-images', 'card-images', false)
on conflict (id) do nothing;

create policy "images lisibles par les joueurs" on storage.objects
  for select to authenticated using (bucket_id = 'card-images');
create policy "images ajoutées par l'admin" on storage.objects
  for insert to authenticated with check (bucket_id = 'card-images' and public.is_admin());
create policy "images modifiées par l'admin" on storage.objects
  for update to authenticated
  using (bucket_id = 'card-images' and public.is_admin())
  with check (bucket_id = 'card-images' and public.is_admin());
create policy "images supprimées par l'admin" on storage.objects
  for delete to authenticated using (bucket_id = 'card-images' and public.is_admin());

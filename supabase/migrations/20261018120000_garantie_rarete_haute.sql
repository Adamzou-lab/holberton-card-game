-- Garantie : la rareté la plus haute sort au plus tard au N-ième booster sans elle (100 par défaut).

alter table public.profiles
  add column pity_counter int not null default 0 check (pity_counter >= 0);

alter table public.game_settings
  add column pity_threshold int not null default 100 check (pity_threshold between 0 and 1000);

-- Même tirage qu'au départ, avec la garantie sur la dernière carte du booster.
create or replace function public.open_booster()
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
     set last_booster_at = now(),
         boosters_opened = p.boosters_opened + 1,
         pity_counter = case when v_got_top then 0 else p.pity_counter + 1 end
   where p.id = v_uid;

  insert into public.booster_openings (user_id, user_card_ids) values (v_uid, v_ids);
end
$$;

-- Statut du booster : on ajoute le nombre de boosters avant la garantie (null si désactivée).
drop function public.booster_status();
create function public.booster_status()
returns table (next_booster_at timestamptz, server_now timestamptz, booster_size int, pity_left int)
language sql
stable
set search_path = ''
as $$
  select
    case
      when p.last_booster_at is null then now()
      else p.last_booster_at + g.booster_cooldown
    end,
    now(),
    g.booster_size,
    case when g.pity_threshold > 0 then greatest(1, g.pity_threshold - p.pity_counter) end
  from public.profiles p
  cross join public.game_settings g
  where p.id = auth.uid()
$$;

revoke execute on function public.open_booster(), public.booster_status() from public, anon;
grant execute on function public.open_booster(), public.booster_status() to authenticated;

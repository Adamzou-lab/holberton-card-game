-- Corrections avant la sortie.
-- 1. Garantie : le compteur ne repart à zéro que sur la plus haute rareté du jeu (Mythique), ou quand
--    la garantie est utilisée. Avant, tirer la meilleure rareté d'un petit booster (une Rare dans
--    Five par exemple) effaçait la progression vers la Mythique.
-- 2. Tirage : message propre si une rareté n'a plus de carte entre deux requêtes.
-- 3. Recyclage : les exemplaires sont verrouillés pendant le calcul, et seuls ceux qui appartiennent
--    encore au joueur sont supprimés et payés (un échange accepté au même instant ne fait rien perdre).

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
       order by -ln(1 - random()) / r.drop_weight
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

create or replace function public.recycle_duplicates(p_card_id uuid default null)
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
    from private.spare_copies(v_uid, p_card_id) s;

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

revoke execute on function public.recycle_duplicates(uuid) from public, anon;
grant execute on function public.recycle_duplicates(uuid) to authenticated;

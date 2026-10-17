-- Amis : pseudo unique par joueur, demandes d'ami, échanges réservés aux amis.

-- ---------------------------------------------------------------------------
-- Pseudo
-- ---------------------------------------------------------------------------

-- Base de pseudo à partir d'un nom : minuscules, sans accents, espaces en « _ », 16 caractères max.
create function public.nickname_base(p_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select left(
    trim(both '_.' from regexp_replace(
      regexp_replace(
        lower(translate(coalesce(p_name, ''),
          'àâäáãåçéèêëíìîïñóòôöõúùûüýÿÀÂÄÁÃÅÇÉÈÊËÍÌÎÏÑÓÒÔÖÕÚÙÛÜÝ',
          'aaaaaaceeeeiiiinooooouuuuyyAAAAAACEEEEIIIINOOOOOUUUUY')),
        '\s+', '_', 'g'),
      '[^a-z0-9_.]+', '', 'g')),
    16)
$$;

-- Pseudo libre : la base, ou la base suivie de 4 chiffres si elle est déjà prise.
create function public.generate_nickname(p_name text)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_base text := public.nickname_base(p_name);
  v_try text;
  v_attempts int := 0;
begin
  if length(v_base) < 3 then
    v_base := 'joueur';
  end if;
  v_try := v_base;
  while exists (select 1 from public.profiles p where p.nickname = v_try) loop
    v_attempts := v_attempts + 1;
    if v_attempts > 50 then
      raise exception 'Impossible de générer un pseudo libre';
    end if;
    v_try := v_base || (floor(random() * 9000) + 1000)::int::text;
  end loop;
  return v_try;
end
$$;

alter table public.profiles add column nickname text;

-- Pseudos des joueurs déjà inscrits, un par un pour garantir l'unicité.
do $$
declare
  r record;
begin
  for r in select id, username from public.profiles order by created_at loop
    update public.profiles set nickname = public.generate_nickname(r.username) where id = r.id;
  end loop;
end
$$;

alter table public.profiles
  alter column nickname set not null,
  add constraint profiles_nickname_format check (nickname ~ '^[a-z0-9_.]{3,20}$');
create unique index profiles_nickname_key on public.profiles (nickname);

-- Inscription : profil avec pseudo généré. Seules les inscriptions Discord sont acceptées.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := left(coalesce(
    new.raw_user_meta_data -> 'custom_claims' ->> 'global_name',
    new.raw_user_meta_data ->> 'full_name',
    new.raw_user_meta_data ->> 'name',
    'Joueur'
  ), 40);
begin
  if session_user = 'supabase_auth_admin'
     and coalesce(new.raw_app_meta_data ->> 'provider', '') <> 'discord' then
    raise exception 'Inscription possible uniquement avec Discord' using errcode = '42501';
  end if;

  -- Deux inscriptions simultanées peuvent viser le même pseudo : on réessaie.
  for attempt in 1..5 loop
    begin
      insert into public.profiles (id, username, avatar_url, nickname)
      values (new.id, v_name, new.raw_user_meta_data ->> 'avatar_url', public.generate_nickname(v_name));
      exit;
    exception when unique_violation then
      if attempt = 5 then
        raise;
      end if;
    end;
  end loop;
  return new;
end
$$;

-- Changer son pseudo (3 à 20 caractères : lettres minuscules, chiffres, « _ » et « . »).
create function public.set_nickname(p_nickname text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_nick text := lower(ltrim(trim(both from coalesce(p_nickname, '')), '@'));
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;
  if v_nick !~ '^[a-z0-9_.]{3,20}$' then
    raise exception 'Pseudo invalide : 3 à 20 caractères, lettres, chiffres, « _ » ou « . »'
      using errcode = '22023', hint = 'invalid_nickname';
  end if;
  begin
    update public.profiles p set nickname = v_nick where p.id = v_uid;
  exception when unique_violation then
    raise exception 'Ce pseudo est déjà pris' using errcode = '23505', hint = 'nickname_taken';
  end;
  return v_nick;
end
$$;

-- ---------------------------------------------------------------------------
-- Amitiés
-- ---------------------------------------------------------------------------

create table public.friendships (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles (id) on delete cascade,
  addressee_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  check (requester_id <> addressee_id)
);
-- Une seule relation par paire de joueurs, quel que soit le sens.
create unique index friendships_pair_key on public.friendships
  (least(requester_id, addressee_id), greatest(requester_id, addressee_id));
create index friendships_addressee_idx on public.friendships (addressee_id, status);

alter table public.friendships enable row level security;
create policy "amitiés visibles des deux joueurs" on public.friendships
  for select to authenticated
  using ((select auth.uid()) in (requester_id, addressee_id));

create function public.are_friends(p_a uuid, p_b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.friendships f
     where f.status = 'accepted'
       and least(f.requester_id, f.addressee_id) = least(p_a, p_b)
       and greatest(f.requester_id, f.addressee_id) = greatest(p_a, p_b)
  )
$$;

-- Demande d'ami par pseudo. Si l'autre joueur nous avait déjà demandé, l'amitié est acceptée.
-- Renvoie 'requested' ou 'accepted'.
create function public.send_friend_request(p_nickname text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_target uuid;
  v_existing public.friendships;
begin
  if v_uid is null then
    raise exception 'Connexion requise' using errcode = '28000';
  end if;
  select p.id into v_target
    from public.profiles p
   where p.nickname = lower(ltrim(trim(both from coalesce(p_nickname, '')), '@'));
  if v_target is null then
    raise exception 'Aucun joueur avec ce pseudo' using errcode = 'P0002', hint = 'unknown_nickname';
  end if;
  if v_target = v_uid then
    raise exception 'Tu ne peux pas t''ajouter toi-même' using errcode = '22023', hint = 'self';
  end if;

  select * into v_existing
    from public.friendships f
   where least(f.requester_id, f.addressee_id) = least(v_uid, v_target)
     and greatest(f.requester_id, f.addressee_id) = greatest(v_uid, v_target)
     for update;

  if found then
    if v_existing.status = 'accepted' then
      raise exception 'Vous êtes déjà amis' using errcode = 'P0001', hint = 'already_friends';
    end if;
    if v_existing.requester_id = v_uid then
      raise exception 'Demande déjà envoyée' using errcode = 'P0001', hint = 'already_requested';
    end if;
    update public.friendships f
       set status = 'accepted', responded_at = now()
     where f.id = v_existing.id;
    return 'accepted';
  end if;

  if (select count(*) from public.friendships f
       where f.requester_id = v_uid and f.status = 'pending') >= 50 then
    raise exception 'Trop de demandes en attente (50 au plus)' using errcode = 'P0001', hint = 'too_many_requests';
  end if;

  insert into public.friendships (requester_id, addressee_id) values (v_uid, v_target);
  return 'requested';
end
$$;

-- Accepter ou refuser une demande reçue (un refus supprime la demande).
create function public.respond_friend_request(p_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(p_accept, false) then
    update public.friendships f
       set status = 'accepted', responded_at = now()
     where f.id = p_id and f.addressee_id = auth.uid() and f.status = 'pending';
  else
    delete from public.friendships f
     where f.id = p_id and f.addressee_id = auth.uid() and f.status = 'pending';
  end if;
  if not found then
    raise exception 'Demande introuvable' using errcode = 'P0002';
  end if;
end
$$;

create function public.cancel_friend_request(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.friendships f
   where f.id = p_id and f.requester_id = auth.uid() and f.status = 'pending';
  if not found then
    raise exception 'Demande introuvable' using errcode = 'P0002';
  end if;
end
$$;

-- Retirer un ami, sans prévenir l'autre. Les offres d'échange en attente entre eux sont annulées.
create function public.remove_friend(p_friend uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  delete from public.friendships f
   where f.status = 'accepted'
     and least(f.requester_id, f.addressee_id) = least(v_uid, p_friend)
     and greatest(f.requester_id, f.addressee_id) = greatest(v_uid, p_friend);
  if not found then
    raise exception 'Ce joueur n''est pas dans tes amis' using errcode = 'P0002';
  end if;
  update public.trades t
     set status = 'cancelled', resolved_at = now()
   where t.status = 'pending'
     and ((t.proposer_id = v_uid and t.recipient_id = p_friend)
       or (t.proposer_id = p_friend and t.recipient_id = v_uid));
end
$$;

-- ---------------------------------------------------------------------------
-- Échanges réservés aux amis
-- ---------------------------------------------------------------------------

create or replace function public.propose_trade(p_recipient uuid, p_offered uuid[], p_requested uuid[])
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
  if not public.are_friends(v_uid, p_recipient) then
    raise exception 'Les échanges se font entre amis : ajoute d''abord ce joueur'
      using errcode = 'P0001', hint = 'not_friends';
  end if;
  if (select count(*) from public.trades t where t.proposer_id = v_uid and t.status = 'pending') >= 20 then
    raise exception 'Tu as déjà 20 offres en attente : annule-en avant d''en proposer d''autres'
      using errcode = 'P0001', hint = 'too_many_offers';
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

-- Même fonction qu'au départ : on refuse en plus d'accepter si les joueurs ne sont plus amis.
create or replace function public.respond_trade(p_trade uuid, p_accept boolean)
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

  if not public.are_friends(v_trade.proposer_id, v_trade.recipient_id) then
    update public.trades t set status = 'invalid', resolved_at = now() where t.id = p_trade;
    return 'invalid';
  end if;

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

-- ---------------------------------------------------------------------------
-- Droits d'exécution
-- ---------------------------------------------------------------------------

revoke execute on function
  public.nickname_base(text),
  public.generate_nickname(text),
  public.are_friends(uuid, uuid)
from public, anon, authenticated;

revoke execute on function
  public.set_nickname(text),
  public.send_friend_request(text),
  public.respond_friend_request(uuid, boolean),
  public.cancel_friend_request(uuid),
  public.remove_friend(uuid),
  public.propose_trade(uuid, uuid[], uuid[]),
  public.respond_trade(uuid, boolean)
from public, anon;

grant execute on function
  public.set_nickname(text),
  public.send_friend_request(text),
  public.respond_friend_request(uuid, boolean),
  public.cancel_friend_request(uuid),
  public.remove_friend(uuid),
  public.propose_trade(uuid, uuid[], uuid[]),
  public.respond_trade(uuid, boolean)
to authenticated;

revoke execute on function public.handle_new_user() from public, anon, authenticated;

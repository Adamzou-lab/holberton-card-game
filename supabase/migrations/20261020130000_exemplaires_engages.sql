-- Échanges : un exemplaire ne peut être proposé que dans une seule offre en cours à la fois.
-- Avant, le même exemplaire pouvait partir dans deux offres : la première acceptée rendait l'autre
-- invalide alors qu'un autre exemplaire était libre.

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
  -- Verrou sur le profil : deux offres (ou une offre et un recyclage) du même joueur passent l'une
  -- après l'autre, ce qui rend fiables la limite de 20 offres et le contrôle des exemplaires engagés.
  perform 1 from public.profiles p where p.id = v_uid for update;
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
  if exists (
    select 1
      from public.trade_items ti
      join public.trades t on t.id = ti.trade_id
     where t.status = 'pending' and ti.user_card_id = any (v_offered)
  ) then
    raise exception 'Un de tes exemplaires est déjà engagé dans une autre offre en cours'
      using errcode = 'P0001', hint = 'copy_engaged';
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

revoke execute on function public.propose_trade(uuid, uuid[], uuid[]) from public, anon;
grant execute on function public.propose_trade(uuid, uuid[], uuid[]) to authenticated;

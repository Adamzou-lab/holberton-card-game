-- Échanges : au plus 20 offres en attente par joueur, pour éviter le spam.
-- Même fonction qu'au départ, avec cette vérification en plus.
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

revoke execute on function public.propose_trade(uuid, uuid[], uuid[]) from public, anon;
grant execute on function public.propose_trade(uuid, uuid[], uuid[]) to authenticated;

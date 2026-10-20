-- Administration : comptage des exemplaires fait par la base (une lecture directe est tronquée à
-- 1000 lignes), et plus aucune suppression de carte possible tant qu'un joueur en a un exemplaire.

create function public.admin_copy_counts()
returns table (card_id uuid, copies int)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Réservé à l''administration' using errcode = '42501';
  end if;
  return query
    select uc.card_id, count(*)::int from public.user_cards uc group by uc.card_id;
end
$$;

revoke execute on function public.admin_copy_counts() from public, anon;
grant execute on function public.admin_copy_counts() to authenticated;

-- Avant, supprimer une carte effaçait en cascade les exemplaires des joueurs.
alter table public.user_cards
  drop constraint user_cards_card_id_fkey,
  add constraint user_cards_card_id_fkey
    foreign key (card_id) references public.cards (id) on delete restrict;

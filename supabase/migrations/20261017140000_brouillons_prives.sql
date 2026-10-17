-- Les cartes en brouillon (inactives et possédées par personne) et leurs photos
-- ne sont visibles que de l'admin. Une carte retirée du jeu reste visible tant que
-- quelqu'un la possède (collections, échanges).

drop policy "cartes lisibles" on public.cards;
create policy "cartes lisibles" on public.cards
  for select to authenticated
  using (
    is_active
    or public.is_admin()
    or exists (select 1 from public.user_cards uc where uc.card_id = cards.id)
  );

drop policy "images lisibles par les joueurs" on storage.objects;
create policy "images lisibles par les joueurs" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'card-images'
    and (
      public.is_admin()
      or exists (
        select 1
          from public.cards c
         where c.image_path = objects.name
           and (c.is_active or exists (select 1 from public.user_cards uc where uc.card_id = c.id))
      )
    )
  );

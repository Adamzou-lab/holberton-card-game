-- Notifications privées : un message que seul son destinataire voit (félicitations, cadeau...).
-- L'admin les envoie ; le joueur les voit arriver en direct et les marque comme lues.

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 80),
  body text not null default '' check (length(body) <= 600),
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index notifications_unread_idx on public.notifications (user_id) where read_at is null;

alter table public.notifications enable row level security;

create policy "notifications lisibles par leur destinataire" on public.notifications
  for select to authenticated using (user_id = (select auth.uid()) or public.is_admin());
create policy "notifications gérées par l'admin" on public.notifications
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Une notification envoyée apparaît tout de suite chez son destinataire s'il a le site ouvert.
alter publication supabase_realtime add table public.notifications;

-- Le joueur marque ses notifications comme lues, et seulement les siennes.
create function public.read_notifications(p_ids uuid[])
returns void
language sql
security definer
set search_path = ''
as $$
  update public.notifications
     set read_at = now()
   where id = any (p_ids) and user_id = (select auth.uid()) and read_at is null;
$$;

revoke execute on function public.read_notifications(uuid[]) from public, anon;
grant execute on function public.read_notifications(uuid[]) to authenticated;

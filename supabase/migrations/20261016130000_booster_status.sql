-- Prochain booster disponible, calculé avec l'heure du serveur (l'horloge du navigateur n'est pas fiable).
create function public.booster_status()
returns table (next_booster_at timestamptz, server_now timestamptz, booster_size int)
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
    g.booster_size
  from public.profiles p
  cross join public.game_settings g
  where p.id = auth.uid()
$$;

revoke execute on function public.booster_status() from public, anon;
grant execute on function public.booster_status() to authenticated;

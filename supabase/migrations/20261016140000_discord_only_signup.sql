-- Seules les inscriptions via Discord sont acceptées.
-- session_user est le rôle de connexion : supabase_auth_admin quand l'inscription vient du service Auth,
-- postgres quand on insère des comptes à la main (seed local).
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if session_user = 'supabase_auth_admin'
     and coalesce(new.raw_app_meta_data ->> 'provider', '') <> 'discord' then
    raise exception 'Inscription possible uniquement avec Discord' using errcode = '42501';
  end if;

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

revoke execute on function public.handle_new_user() from public, anon, authenticated;

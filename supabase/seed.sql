-- Données de développement LOCAL uniquement (appliquées par `supabase db reset`, jamais en production).
-- Les raretés et cartes ci-dessous sont des exemples fictifs, à remplacer par les vraies.

insert into public.rarities (id, name, color, drop_weight, sort_order) values
  ('commune', 'Commune', '#b5b1bb', 58.5, 1),
  ('rare', 'Rare', '#4d9bff', 28, 2),
  ('epique', 'Épique', '#b072ff', 10, 3),
  ('legendaire', 'Légendaire', '#f5c518', 3, 4),
  ('mythique', 'Mythique', '#ff3d6a', 0.5, 5);

insert into public.cards (name, subtitle, rarity_id) values
  ('Carte exemple 01', 'Cohorte test', 'commune'),
  ('Carte exemple 02', 'Cohorte test', 'commune'),
  ('Carte exemple 03', 'Cohorte test', 'commune'),
  ('Carte exemple 04', 'Cohorte test', 'commune'),
  ('Carte exemple 05', 'Cohorte test', 'commune'),
  ('Carte exemple 06', 'Cohorte test', 'rare'),
  ('Carte exemple 07', 'Cohorte test', 'rare'),
  ('Carte exemple 08', 'Cohorte test', 'rare'),
  ('Carte exemple 09', 'Cohorte test', 'epique'),
  ('Carte exemple 10', 'Cohorte test', 'epique'),
  ('Carte exemple 11', 'Cohorte test', 'legendaire'),
  ('Carte exemple 12', 'Cohorte test', 'mythique');

-- Comptes de test locaux (connexion par mot de passe, formulaire visible seulement en développement).
-- Mot de passe commun des comptes de test : wdulmdI-uh5nTJdB
do $$
declare
  u record;
begin
  for u in
    select * from (values
      ('00000000-0000-4000-8000-000000000001'::uuid, 'admin@test.local', 'Admin Test', true),
      ('00000000-0000-4000-8000-000000000002'::uuid, 'joueur.a@test.local', 'Joueur A', false),
      ('00000000-0000-4000-8000-000000000003'::uuid, 'joueur.b@test.local', 'Joueur B', false)
    ) as t (id, email, display_name, admin)
  loop
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change
    ) values (
      '00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated', u.email,
      extensions.crypt('wdulmdI-uh5nTJdB', extensions.gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}', jsonb_build_object('full_name', u.display_name),
      now(), now(), '', '', '', ''
    );
    insert into auth.identities (
      provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at
    ) values (
      u.id::text, u.id, jsonb_build_object('sub', u.id::text, 'email', u.email),
      'email', now(), now(), now()
    );
    update public.profiles set is_admin = u.admin where id = u.id;
  end loop;
end
$$;

-- Les échanges se font entre amis : A et B le sont déjà pour les tests locaux.
insert into public.friendships (requester_id, addressee_id, status, responded_at) values
  ('00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000003', 'accepted', now());

-- Premiers personnages du jeu, sans carte pour l'instant : ils restent invisibles des joueurs
-- tant qu'aucune de leurs cartes n'est en jeu. Les cartes se créent dans /admin.

insert into public.characters (name, category_id) values
  ('Adam', 'etudiant'),
  ('Soufiane', 'etudiant'),
  ('Noham', 'etudiant'),
  ('Niko', 'etudiant'),
  ('Laurent', 'etudiant'),
  ('Yo', 'etudiant'),
  ('Jonathan', 'etudiant'),
  ('David', 'etudiant'),
  ('Erwan', 'etudiant'),
  ('Panaki', 'etudiant'),
  ('Kevin', 'etudiant'),
  ('Sofian', 'staff'),
  ('Lucas', 'staff')
on conflict do nothing;

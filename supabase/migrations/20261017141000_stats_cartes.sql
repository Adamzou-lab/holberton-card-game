-- Deux stats par carte (0 à 99), avec des noms réglables pour tout le jeu.
alter table public.cards
  add column stat_1 smallint check (stat_1 between 0 and 99),
  add column stat_2 smallint check (stat_2 between 0 and 99);

alter table public.game_settings
  add column stat_labels text[] not null default array['POW', 'AURA']
    check (cardinality(stat_labels) = 2 and array_position(stat_labels, null) is null);

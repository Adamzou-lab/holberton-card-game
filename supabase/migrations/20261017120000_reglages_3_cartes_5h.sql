-- Réglages de lancement : 3 cartes par booster, un booster toutes les 5 heures.
alter table public.game_settings
  alter column booster_size set default 3,
  alter column booster_cooldown set default interval '5 hours';

update public.game_settings
   set booster_size = 3,
       booster_cooldown = interval '5 hours';

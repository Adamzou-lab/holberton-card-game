-- Catalogue en direct : quand l'admin change un réglage, une rareté, un booster ou un événement de
-- taux, les pages déjà ouvertes rechargent le catalogue sans que les joueurs aient à actualiser.

alter publication supabase_realtime
  add table public.game_settings, public.rarities, public.boosters, public.rate_events;

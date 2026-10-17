import { createClient } from '@supabase/supabase-js';

// La clé publique (publishable) peut être exposée au navigateur : ce sont les règles RLS
// et les fonctions SQL qui protègent les données.
export const supabase = createClient(
	import.meta.env.VITE_SUPABASE_URL,
	import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY,
	{ auth: { flowType: 'pkce', detectSessionInUrl: true, persistSession: true } }
);

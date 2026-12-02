import 'server-only';
import { createClient } from '@supabase/supabase-js';

// No cookies ni sesión de usuario en este cliente privilegiado.
export function createCommerceClient() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.SUPABASE_SECRET_KEY;
  if (!url || !key) throw new Error('Falta la configuración privada de comercio.');
  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
}

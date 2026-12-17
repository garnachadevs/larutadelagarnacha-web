import 'server-only';

import { notFound, redirect } from 'next/navigation';
import { createClient } from '@/utils/supabase/server';
import { isLocalAuthTest } from '@/lib/auth-captcha';

export async function requireAdminPanel(rawLocale: string) {
  const locale = rawLocale === 'en' ? 'en' : 'es';

  // Panel habilitado exclusivamente en el entorno local de prueba.
  if (!isLocalAuthTest()) {
    notFound();
  }

  const supabase = await createClient();

  const { data: auth, error: authError } =
    await supabase.auth.getUser();

  if (authError || !auth.user) {
    redirect(`/${locale}/login`);
  }

  const { data: authorized, error: permissionError } =
    await supabase.rpc('es_administrador_panel');

  if (permissionError || authorized !== true) {
    notFound();
  }

  return { supabase, user: auth.user };
}

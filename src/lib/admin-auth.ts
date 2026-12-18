import 'server-only';

import { notFound, redirect } from 'next/navigation';
import { createClient } from '@/utils/supabase/server';
import { isLocalAuthTest } from '@/lib/auth-captcha';

export async function requireAdminIdentity(rawLocale: string) {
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
    await supabase.rpc('es_administrador_panel_identidad');

  if (permissionError || authorized !== true) {
    notFound();
  }

  return { supabase, user: auth.user };
}

// Every administrative data page and mutation requires the current approved
// factor. The identity-only guard is reserved for the challenge screen.
export async function requireAdminPanel(rawLocale: string) {
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const state = await requireAdminIdentity(locale);
  const { data: approved, error } =
    await state.supabase.rpc('es_administrador_panel_mfa');
  if (error) notFound();
  if (approved !== true) redirect(`/${locale}/admin/seguridad`);
  return state;
}

'use server';

import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';

export interface CancelSessionState {
  status: 'idle' | 'invalid' | 'conflict' | 'busy' | 'protected' | 'error';
}

export async function cancelAdminSession(
  _previousState: CancelSessionState,
  form: FormData,
): Promise<CancelSessionState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const sessionId = form.get('session_id');
  const version = form.get('version');

  if (
    typeof sessionId !== 'string' ||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(sessionId) ||
    typeof version !== 'string' || !/^[0-9a-f]{32}$/.test(version) ||
    form.get('confirmed') !== 'true'
  ) {
    return { status: 'invalid' };
  }

  const { data, error } = await supabase.rpc('cancelar_sesion_admin', {
    p_sesion_id: sessionId,
    p_version: version,
  });

  if (error?.code === '42501') notFound();
  if (error?.code === '22023') return { status: 'invalid' };
  if (error?.code === '23514') return { status: 'protected' };
  if (error?.code === '40001') return { status: 'conflict' };
  if (error?.code === '55P03' || error?.code === '40P01') {
    return { status: 'busy' };
  }
  if (error || data !== sessionId.toLowerCase()) return { status: 'error' };

  for (const lang of ['es', 'en']) {
    revalidatePath(`/${lang}/admin`);
    revalidatePath(`/${lang}/admin/tours`);
    revalidatePath(`/${lang}/tours`);
    revalidatePath(`/${lang}/checkout`);
    revalidatePath(`/${lang}`);
  }
  redirect(`/${locale}/admin/tours`);
}

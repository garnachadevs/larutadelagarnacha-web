'use server';

import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';

export interface SessionSalesState {
  status: 'idle' | 'invalid' | 'busy' | 'error';
}

export async function configureAdminSessionSales(
  _previousState: SessionSalesState,
  form: FormData,
): Promise<SessionSalesState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const sessionId = form.get('session_id');
  const nextState = form.get('suspended');

  if (
    typeof sessionId !== 'string' ||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(sessionId) ||
    (nextState !== 'true' && nextState !== 'false')
  ) {
    return { status: 'invalid' };
  }

  const { data, error } = await supabase.rpc(
    'configurar_ventas_sesion_admin',
    {
      p_sesion_id: sessionId,
      p_suspendidas: nextState === 'true',
    },
  );

  if (error?.code === '42501') notFound();
  if (error?.code === '22023') return { status: 'invalid' };
  if (['55P03', '40001', '40P01'].includes(error?.code ?? '')) {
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

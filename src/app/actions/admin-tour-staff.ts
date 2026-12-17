'use server';

import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';

export interface StaffFormState {
  status: 'idle' | 'invalid' | 'accountNotFound' | 'busy' | 'error';
}

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function isUuid(value: unknown): value is string {
  return typeof value === 'string' && uuidPattern.test(value);
}

function mutationError(code?: string, registration = false): StaffFormState {
  if (code === '42501') notFound();
  if (code === '22023') {
    return { status: registration ? 'accountNotFound' : 'invalid' };
  }
  if (code === '55P03' || code === '40P01' || code === '40001') {
    return { status: 'busy' };
  }
  return { status: 'error' };
}

function finish(locale: string): never {
  for (const lang of ['es', 'en']) {
    revalidatePath(`/${lang}/admin`);
    revalidatePath(`/${lang}/admin/colaboradores`);
    revalidatePath(`/${lang}/admin/tours`);
    revalidatePath(`/${lang}/mi-cuenta`);
    revalidatePath(`/${lang}/control-acceso`);
  }
  redirect(`/${locale}/admin/colaboradores`);
}

export async function registerAdminStaff(
  _previous: StaffFormState,
  form: FormData,
): Promise<StaffFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const raw = form.get('email');
  const email = typeof raw === 'string' ? raw.trim().toLowerCase() : '';
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return { status: 'invalid' };
  }

  const { data, error } = await supabase.rpc('registrar_colaborador_tour_admin', {
    p_email: email,
  });
  if (error) return mutationError(error.code, true);
  if (!isUuid(data)) return { status: 'error' };
  finish(locale);
}

export async function changeAdminStaffAccess(
  _previous: StaffFormState,
  form: FormData,
): Promise<StaffFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const userId = form.get('user_id');
  const kind = form.get('kind');
  const active = form.get('active');
  const sessionId = form.get('session_id');

  if (
    !isUuid(userId) ||
    (kind !== 'staff' && kind !== 'assignment') ||
    (active !== 'true' && active !== 'false') ||
    (active === 'false' && form.get('confirmed') !== 'true') ||
    (kind === 'assignment' && !isUuid(sessionId))
  ) {
    return { status: 'invalid' };
  }

  const { data, error } = kind === 'staff'
    ? await supabase.rpc('configurar_colaborador_tour_admin', {
        p_usuario_id: userId,
        p_activo: active === 'true',
      })
    : await supabase.rpc('configurar_asignacion_tour_admin', {
        p_sesion_id: sessionId,
        p_colaborador_id: userId,
        p_activo: active === 'true',
      });

  if (error) return mutationError(error.code);
  const expected = kind === 'staff' ? userId : sessionId;
  if (!isUuid(expected) || data !== expected.toLowerCase()) return { status: 'error' };
  finish(locale);
}

'use server';

import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';
import { toLocalMinute, type EditableSession } from '@/lib/admin-session-fields';

export interface SessionFormState {
  status: 'idle' | 'invalid' | 'duplicate' | 'conflict' | 'busy' | 'error';
}

function readText(form: FormData, field: string): string {
  const value = form.get(field);
  return typeof value === 'string' ? value.trim() : '';
}

function validDate(value: string): boolean {
  if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$/.test(value)) {
    return false;
  }

  const date = new Date(value + ':00Z');

  return Number.isFinite(date.getTime()) &&
    date.toISOString().slice(0, 16) === value;
}

function priceToCents(value: string): number {
  const match = /^([0-9]+)(?:[.]([0-9]{1,2}))?$/.exec(value);

  if (!match) return NaN;

  return Number(match[1]) * 100 +
    Number((match[2] ?? '').padEnd(2, '0'));
}

export async function createAdminSession(
  _previousState: SessionFormState,
  form: FormData,
): Promise<SessionFormState> {

  const locale = readText(form, 'locale') === 'en'
    ? 'en'
    : 'es';

  const { supabase } = await requireAdminPanel(locale);

  const tourId = readText(form, 'tour_id');
  const inicio = readText(form, 'inicio');
  const fin = readText(form, 'fin');
  const ventasDesde = readText(form, 'ventas_desde');
  const ventasHasta = readText(form, 'ventas_hasta');

  const precio = priceToCents(readText(form, 'precio'));
  const rawCapacidad = readText(form, 'capacidad');
  const capacidad = Number(rawCapacidad);
  const pickup = form.get('pickup') === 'true';

  if (
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(tourId) ||
    ![inicio, fin, ventasDesde, ventasHasta].every(validDate) ||
    fin <= inicio ||
    ventasDesde >= ventasHasta ||
    ventasHasta > inicio ||
    !Number.isSafeInteger(precio) ||
    precio <= 0 ||
    precio > 2147483647 ||
    !/^[0-9]+$/.test(rawCapacidad) ||
    !Number.isSafeInteger(capacidad) ||
    capacidad <= 0 ||
    capacidad > 2147483647
  ) {
    return { status: 'invalid' };
  }

  const { data, error } =
    await supabase.rpc('crear_sesion_tour_admin', {
      p_tour_id: tourId,
      p_inicio_local: inicio,
      p_fin_local: fin,
      p_ventas_desde_local: ventasDesde,
      p_ventas_hasta_local: ventasHasta,
      p_precio_centavos: precio,
      p_capacidad: capacidad,
      p_entrega_merch_habilitada: pickup,
    });

  if (error?.code === '42501') {
    notFound();
  }

  if (error?.code === '23505') {
    return { status: 'duplicate' };
  }

  if (
    error?.code === '22023' ||
    error?.code === '22007' ||
    error?.code === '22008'
  ) {
    return { status: 'invalid' };
  }

  if (error || typeof data !== 'string') {
    return { status: 'error' };
  }

  revalidatePath('/es/admin');
  revalidatePath('/en/admin');
  revalidatePath('/es/admin/tours');
  revalidatePath('/en/admin/tours');

  redirect(`/${locale}/admin/tours`);
}

export interface PublishSessionState {
  status: 'idle' | 'invalid' | 'error';
}

export async function publishAdminSession(
  _previousState: PublishSessionState,
  form: FormData,
): Promise<PublishSessionState> {

  const locale = readText(form, 'locale') === 'en'
    ? 'en'
    : 'es';

  const { supabase } = await requireAdminPanel(locale);

  const sessionId = readText(form, 'session_id');

  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(sessionId)) {
    return { status: 'invalid' };
  }

  const { data, error } = await supabase.rpc(
    'publicar_sesion_admin',
    { p_sesion_id: sessionId },
  );

  if (error?.code === '42501') {
    notFound();
  }

  if (error?.code === '22023') {
    return { status: 'invalid' };
  }

  if (error || data !== sessionId) {
    return { status: 'error' };
  }

  for (const lang of ['es', 'en']) {
    revalidatePath(`/${lang}/admin`);
    revalidatePath(`/${lang}/admin/tours`);
    revalidatePath(`/${lang}/tours`);
    revalidatePath(`/${lang}`);
  }

  redirect(`/${locale}/admin/tours`);
}

export async function editAdminSession(
  _previousState: SessionFormState,
  form: FormData,
): Promise<SessionFormState> {
  const locale = readText(form, 'locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);

  const tourId = readText(form, 'tour_id').toLowerCase();
  const sessionId = readText(form, 'session_id').toLowerCase();
  const version = readText(form, 'version');
  const inicio = readText(form, 'inicio');
  const fin = readText(form, 'fin');
  const ventasDesde = readText(form, 'ventas_desde');
  const ventasHasta = readText(form, 'ventas_hasta');
  const precio = priceToCents(readText(form, 'precio'));
  const rawCapacidad = readText(form, 'capacidad');
  const capacidad = Number(rawCapacidad);
  const pickup = form.get('pickup') === 'true';

  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

  if (
    !uuid.test(tourId) ||
    !uuid.test(sessionId) ||
    !/^[0-9a-f]{32}$/.test(version) ||
    ![inicio, fin, ventasDesde, ventasHasta].every(validDate) ||
    !Number.isSafeInteger(precio) ||
    precio <= 0 ||
    precio > 2147483647 ||
    !/^[0-9]+$/.test(rawCapacidad) ||
    !Number.isSafeInteger(capacidad) ||
    capacidad <= 0 ||
    capacidad > 2147483647
  ) {
    return { status: 'invalid' };
  }

  // Comparar con la version y los valores actuales en el servidor.
  // La RPC de escritura vuelve a comprobarlos bajo bloqueo.
  const { data: rows, error: readError } = await supabase.rpc(
    'obtener_sesion_admin',
    { p_sesion_id: sessionId },
  );

  if (readError?.code === '42501') notFound();
  if (readError || !Array.isArray(rows)) return { status: 'error' };
  if (rows.length !== 1) notFound();

  const current = rows[0] as EditableSession;
  if (current.id !== sessionId || current.tour_id !== tourId) notFound();
  if (current.version !== version) return { status: 'conflict' };
  if (!current.editable) return { status: 'invalid' };

  // Un campo sin cambios se envia como null: conserva los segundos y
  // microsegundos originales, incluso si el input muestra solo minutos.
  // Las fechas exactas se validan en la base de datos.
  const { data, error } = await supabase.rpc('editar_sesion_admin', {
    p_sesion_id: sessionId,
    p_inicio_local: inicio === toLocalMinute(current.inicio_local) ? null : inicio,
    p_fin_local: fin === toLocalMinute(current.fin_local) ? null : fin,
    p_ventas_desde_local: ventasDesde === toLocalMinute(current.ventas_desde_local) ? null : ventasDesde,
    p_ventas_hasta_local: ventasHasta === toLocalMinute(current.ventas_hasta_local) ? null : ventasHasta,
    p_precio_centavos: precio === current.precio_centavos ? null : precio,
    p_capacidad: capacidad,
    p_entrega_merch_habilitada: pickup === current.entrega_merch_habilitada ? null : pickup,
    p_version: version,
  });

  if (error?.code === '42501') notFound();
  if (error?.code === '23505') return { status: 'duplicate' };
  if (error?.code === '40001') return { status: 'conflict' };
  if (error?.code === '55P03' || error?.code === '40P01') return { status: 'busy' };
  if (error?.code === '22023' || error?.code === '22007' || error?.code === '22008') {
    return { status: 'invalid' };
  }
  if (error || data !== sessionId) return { status: 'error' };

  for (const lang of ['es', 'en']) {
    revalidatePath(`/${lang}/admin`);
    revalidatePath(`/${lang}/admin/tours`);
    revalidatePath(`/${lang}/admin/tours/${tourId}/sesiones/${sessionId}/editar`);
    revalidatePath(`/${lang}/tours`);
    revalidatePath(`/${lang}/tours/${current.slug_tour}`);
    revalidatePath(`/${lang}`);
  }
  redirect(`/${locale}/admin/tours`);
}

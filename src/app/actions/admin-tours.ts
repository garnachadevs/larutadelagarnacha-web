'use server';

import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';

export interface TourFormState {
  status: 'idle' | 'invalid' | 'duplicate' | 'conflict' | 'error';
}

function readText(form: FormData, field: string): string {
  const value = form.get(field);
  return typeof value === 'string' ? value.trim() : '';
}

function readTourFields(form: FormData) {
  const slug = readText(form, 'slug');
  const nombreEs = readText(form, 'nombre_es');
  const nombreEn = readText(form, 'nombre_en');
  const descripcionEs = readText(form, 'descripcion_es');
  const descripcionEn = readText(form, 'descripcion_en');
  const zona = readText(form, 'zona');
  const rawParadas = readText(form, 'paradas');
  const paradas = Number(rawParadas);

  if (
    !/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug) ||
    slug.length > 100 ||
    !nombreEs ||
    nombreEs.length > 160 ||
    nombreEn.length > 160 ||
    descripcionEs.length > 5000 ||
    descripcionEn.length > 5000 ||
    !zona ||
    zona.length > 120 ||
    !/^\d+$/.test(rawParadas) ||
    !Number.isSafeInteger(paradas) ||
    paradas < 0 ||
    paradas > 2147483647
  ) {
    return null;
  }

  return {
    p_slug: slug,
    p_nombre_es: nombreEs,
    p_nombre_en: nombreEn || null,
    p_descripcion_es: descripcionEs || null,
    p_descripcion_en: descripcionEn || null,
    p_zona: zona,
    p_paradas: paradas,
  };
}

export async function createAdminTour(
  _previousState: TourFormState,
  form: FormData,
): Promise<TourFormState> {
  const locale = readText(form, 'locale') === 'en'
    ? 'en'
    : 'es';

  const { supabase } = await requireAdminPanel(locale);


  const fields = readTourFields(form);
  if (!fields) return { status: 'invalid' };

  const { data, error } = await supabase.rpc('crear_tour_admin', fields);

  if (error?.code === '42501') {
    notFound();
  }

  if (error?.code === '23505') {
    return { status: 'duplicate' };
  }

  if (error?.code === '22023') {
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

export async function editAdminTour(
  _previousState: TourFormState,
  form: FormData,
): Promise<TourFormState> {
  const locale = readText(form, 'locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);

  const tourId = readText(form, 'tour_id').toLowerCase();
  const version = readText(form, 'version');
  const fields = readTourFields(form);

  if (
    !fields ||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(tourId) ||
    !/^[0-9a-f]{32}$/.test(version)
  ) {
    return { status: 'invalid' };
  }

  const { data, error } = await supabase.rpc('editar_tour_admin', {
    ...fields,
    p_tour_id: tourId,
    p_version: version,
  });

  if (error?.code === '42501') notFound();
  if (error?.code === '23505') return { status: 'duplicate' };
  if (error?.code === '22023') return { status: 'invalid' };
  if (error?.code === '40001') return { status: 'conflict' };

  if (error || data !== tourId) return { status: 'error' };

  for (const lang of ['es', 'en']) {
    revalidatePath(`/${lang}/admin`);
    revalidatePath(`/${lang}/admin/tours`);
    revalidatePath(`/${lang}/admin/tours/${tourId}/editar`);
    revalidatePath(`/${lang}/tours`);
    revalidatePath(`/${lang}/tours/${fields.p_slug}`);
    revalidatePath(`/${lang}`);
  }

  redirect(`/${locale}/admin/tours`);
}

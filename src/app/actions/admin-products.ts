'use server';

import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';

export interface ProductFormState {
  status: 'idle' | 'invalid' | 'duplicate' | 'protected' | 'conflict' | 'busy' | 'error';
}

export interface EditableProduct {
  id: string;
  slug: string;
  nombre_es: string;
  nombre_en: string | null;
  descripcion_es: string | null;
  descripcion_en: string | null;
  categoria: string;
  etiqueta_es: string | null;
  etiqueta_en: string | null;
  estado: string;
  version: string;
}

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const slugPattern = /^[a-z0-9]+(-[a-z0-9]+)*$/;

function text(form: FormData, key: string) {
  const value = form.get(key);
  return typeof value === 'string' ? value.trim() : '';
}

function readFields(form: FormData) {
  const slug = text(form, 'slug');
  const nombreEs = text(form, 'nombre_es');
  const nombreEn = text(form, 'nombre_en');
  const descripcionEs = text(form, 'descripcion_es');
  const descripcionEn = text(form, 'descripcion_en');
  const categoria = text(form, 'categoria');
  const etiquetaEs = text(form, 'etiqueta_es');
  const etiquetaEn = text(form, 'etiqueta_en');

  if (
    !slugPattern.test(slug) || slug.length > 100 ||
    !nombreEs || nombreEs.length > 160 || nombreEn.length > 160 ||
    descripcionEs.length > 5000 || descripcionEn.length > 5000 ||
    !slugPattern.test(categoria) || categoria.length > 80 ||
    etiquetaEs.length > 80 || etiquetaEn.length > 80
  ) return null;

  return {
    p_slug: slug,
    p_nombre_es: nombreEs,
    p_nombre_en: nombreEn || null,
    p_descripcion_es: descripcionEs || null,
    p_descripcion_en: descripcionEn || null,
    p_categoria: categoria,
    p_etiqueta_es: etiquetaEs || null,
    p_etiqueta_en: etiquetaEn || null,
  };
}

function mutationError(code?: string): ProductFormState {
  if (code === '42501') notFound();
  if (code === '22023') return { status: 'invalid' };
  if (code === '23505') return { status: 'duplicate' };
  if (code === '23514') return { status: 'protected' };
  if (code === '40001') return { status: 'conflict' };
  if (code === '55P03' || code === '40P01') return { status: 'busy' };
  return { status: 'error' };
}

function finish(locale: string, productId: string, slug: string): never {
  for (const lang of ['es', 'en']) {
    revalidatePath(`/${lang}/admin`);
    revalidatePath(`/${lang}/admin/productos`);
    revalidatePath(`/${lang}/admin/productos/${productId}/editar`);
    revalidatePath(`/${lang}/tienda`);
    revalidatePath(`/${lang}/tienda/${slug}`);
    revalidatePath(`/${lang}`);
  }
  redirect(`/${locale}/admin/productos`);
}

export async function createAdminProduct(
  _previous: ProductFormState,
  form: FormData,
): Promise<ProductFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const fields = readFields(form);
  if (!fields) return { status: 'invalid' };

  const { data, error } = await supabase.rpc('crear_producto_admin', fields);
  if (error) return mutationError(error.code);
  if (typeof data !== 'string' || !uuidPattern.test(data)) return { status: 'error' };
  finish(locale, data, fields.p_slug);
}

export async function editAdminProduct(
  _previous: ProductFormState,
  form: FormData,
): Promise<ProductFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const productId = text(form, 'product_id');
  const version = text(form, 'version');
  const fields = readFields(form);

  if (!fields || !uuidPattern.test(productId) || !/^[0-9a-f]{32}$/.test(version)) {
    return { status: 'invalid' };
  }

  const { data, error } = await supabase.rpc('editar_producto_admin', {
    p_producto_id: productId,
    ...fields,
    p_version: version,
  });
  if (error) return mutationError(error.code);
  if (data !== productId.toLowerCase()) return { status: 'error' };
  finish(locale, productId, fields.p_slug);
}

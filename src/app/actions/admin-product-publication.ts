'use server';

import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';

export interface ProductStateFormState {
  status: 'idle' | 'invalid' | 'protected' | 'conflict' | 'busy' | 'error';
}

export interface ProductPublication {
  id: string;
  slug: string;
  nombre_es: string;
  nombre_en: string | null;
  estado: string;
  variantes_total: number | string;
  variantes_activas: number | string;
  activas_sin_inventario: number | string;
  activas_con_disponibilidad: number | string;
  unidades_disponibles: number | string;
  imagenes_total: number | string;
  puede_publicar: boolean;
  version: string;
}

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function text(form: FormData, key: string) {
  const value = form.get(key);
  return typeof value === 'string' ? value.trim() : '';
}

function mutationError(code?: string): ProductStateFormState {
  if (code === '42501') notFound();
  if (code === '22023') return { status: 'invalid' };
  if (code === '23514') return { status: 'protected' };
  if (code === '40001') return { status: 'conflict' };
  if (code === '55P03' || code === '40P01') return { status: 'busy' };
  return { status: 'error' };
}

function finish(locale: string, productId: string, slug: string, variantId?: string): never {
  for (const lang of ['es', 'en']) {
    revalidatePath(`/${lang}/admin`);
    revalidatePath(`/${lang}/admin/productos`);
    revalidatePath(`/${lang}/admin/productos/${productId}/editar`);
    revalidatePath(`/${lang}/admin/productos/${productId}/publicar`);
    if (variantId) {
      revalidatePath(`/${lang}/admin/productos/${productId}/variantes/${variantId}/estado`);
      revalidatePath(`/${lang}/admin/productos/${productId}/variantes/${variantId}/editar`);
      revalidatePath(`/${lang}/admin/productos/${productId}/variantes/${variantId}/inventario`);
    }
    revalidatePath(`/${lang}/tienda`);
    revalidatePath(`/${lang}/tienda/${slug}`);
    revalidatePath(`/${lang}`);
  }
  redirect(`/${locale}/admin/productos`);
}

export async function publishAdminProduct(
  _previous: ProductStateFormState,
  form: FormData,
): Promise<ProductStateFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const productId = text(form, 'product_id').toLowerCase();
  const version = text(form, 'version');
  if (form.get('confirm') !== 'true' || !uuid.test(productId) ||
      !/^[0-9a-f]{32}$/.test(version)) return { status: 'invalid' };

  const { data: products, error: productError } = await supabase.rpc('obtener_publicacion_producto_admin', {
    p_producto_id: productId,
  });
  if (productError) return mutationError(productError.code);
  if (!Array.isArray(products) || products.length !== 1 ||
      products[0].id !== productId || typeof products[0].slug !== 'string') notFound();

  // No sustituir la version aceptada por el administrador por una nueva.
  // La RPC verifica la version, elegibilidad y bloqueos antes de publicar.
  const { data, error } = await supabase.rpc('publicar_producto_admin', {
    p_producto_id: productId, p_version: version,
  });
  if (error) return mutationError(error.code);
  if (data !== productId) return { status: 'error' };
  finish(locale, productId, products[0].slug);
}

export async function configureAdminVariantActive(
  _previous: ProductStateFormState,
  form: FormData,
): Promise<ProductStateFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const productId = text(form, 'product_id').toLowerCase();
  const variantId = text(form, 'variant_id').toLowerCase();
  const version = text(form, 'version');
  const active = text(form, 'active');
  if (form.get('confirm') !== 'true' || !uuid.test(productId) || !uuid.test(variantId) ||
      !/^[0-9a-f]{32}$/.test(version) || !['true', 'false'].includes(active)) return { status: 'invalid' };

  const { data: variants, error: variantError } = await supabase.rpc('obtener_variante_admin', {
    p_variante_id: variantId,
  });
  if (variantError) return mutationError(variantError.code);
  if (!Array.isArray(variants) || variants.length !== 1 || variants[0].id !== variantId ||
      variants[0].producto_id !== productId) notFound();

  const { data: products, error: productError } = await supabase.rpc('obtener_publicacion_producto_admin', {
    p_producto_id: productId,
  });
  if (productError) return mutationError(productError.code);
  if (!Array.isArray(products) || products.length !== 1 ||
      products[0].id !== productId || typeof products[0].slug !== 'string') notFound();

  const { data, error } = await supabase.rpc('configurar_variante_activa_admin', {
    p_variante_id: variantId, p_activo: active === 'true', p_version: version,
  });
  if (error) return mutationError(error.code);
  if (data !== variantId) return { status: 'error' };
  finish(locale, productId, products[0].slug, variantId);
}

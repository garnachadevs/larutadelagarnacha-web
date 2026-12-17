'use server';

import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';

export interface VariantFormState {
  status: 'idle' | 'invalid' | 'duplicate' | 'protected' | 'conflict' | 'busy' | 'error';
}

export interface EditableVariant {
  id: string;
  producto_id: string;
  nombre_es: string;
  nombre_en: string | null;
  estado_producto: string;
  sku: string;
  talla: string;
  color: string;
  precio_centavos: number;
  activo: boolean;
  inventario_registrado: boolean;
  existencias: number | null;
  reservadas: number | null;
  disponibles: number | null;
  tiene_historial: boolean;
  identidad_protegida: boolean;
  precio_protegido: boolean;
  version: string;
}

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function text(form: FormData, key: string) {
  const value = form.get(key);
  return typeof value === 'string' ? value.trim() : '';
}

function readFields(form: FormData) {
  const sku = text(form, 'sku');
  const talla = text(form, 'talla');
  const color = text(form, 'color');
  const price = text(form, 'precio');
  const match = /^([0-9]{1,8})(?:[.,]([0-9]{1,2}))?$/.exec(price);

  if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,79}$/.test(sku) ||
      !talla || talla.length > 60 || !color || color.length > 60 || !match) return null;

  const cents = Number(match[1]) * 100 + Number((match[2] ?? '').padEnd(2, '0'));
  if (!Number.isSafeInteger(cents) || cents < 1 || cents > 2147483647) return null;

  return { p_sku: sku, p_talla: talla, p_color: color, p_precio_centavos: cents };
}

function mutationError(code?: string): VariantFormState {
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

export async function createAdminVariant(
  _previous: VariantFormState,
  form: FormData,
): Promise<VariantFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const productId = text(form, 'product_id').toLowerCase();
  const fields = readFields(form);
  if (!fields || !uuidPattern.test(productId)) return { status: 'invalid' };

  const { data: products, error: productError } = await supabase.rpc('obtener_producto_admin', {
    p_producto_id: productId,
  });
  if (productError) return mutationError(productError.code);
  if (!Array.isArray(products) || products.length !== 1 ||
      products[0].id !== productId || !['borrador', 'publicado'].includes(products[0].estado) ||
      typeof products[0].slug !== 'string') return { status: 'invalid' };

  const { data, error } = await supabase.rpc('crear_variante_admin', {
    p_producto_id: productId,
    ...fields,
  });
  if (error) return mutationError(error.code);
  if (typeof data !== 'string' || !uuidPattern.test(data)) return { status: 'error' };
  finish(locale, productId, products[0].slug);
}

export async function editAdminVariant(
  _previous: VariantFormState,
  form: FormData,
): Promise<VariantFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const productId = text(form, 'product_id').toLowerCase();
  const variantId = text(form, 'variant_id').toLowerCase();
  const version = text(form, 'version');
  const fields = readFields(form);
  if (!fields || !uuidPattern.test(productId) || !uuidPattern.test(variantId) ||
      !/^[0-9a-f]{32}$/.test(version)) return { status: 'invalid' };

  const { data: variants, error: variantError } = await supabase.rpc('obtener_variante_admin', {
    p_variante_id: variantId,
  });
  if (variantError) return mutationError(variantError.code);
  if (!Array.isArray(variants) || variants.length !== 1 ||
      variants[0].id !== variantId || variants[0].producto_id !== productId) notFound();

  const { data: products, error: productError } = await supabase.rpc('obtener_producto_admin', {
    p_producto_id: productId,
  });
  if (productError) return mutationError(productError.code);
  if (!Array.isArray(products) || products.length !== 1 ||
      products[0].id !== productId || !['borrador', 'publicado'].includes(products[0].estado) ||
      typeof products[0].slug !== 'string') return { status: 'invalid' };

  // La RPC vuelve a validar administrador, version y reservas bajo bloqueo.
  const { data, error } = await supabase.rpc('editar_variante_admin', {
    p_variante_id: variantId,
    ...fields,
    p_version: version,
  });
  if (error) return mutationError(error.code);
  if (data !== variantId) return { status: 'error' };
  finish(locale, productId, products[0].slug);
}

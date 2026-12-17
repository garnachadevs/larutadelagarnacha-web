'use server';

import { revalidatePath } from 'next/cache';
import { notFound, redirect } from 'next/navigation';
import { requireAdminPanel } from '@/lib/admin-auth';

export interface InventoryFormState {
  status: 'idle' | 'invalid' | 'duplicate' | 'protected' | 'conflict' | 'busy' | 'error';
}

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function text(form: FormData, key: string) {
  const value = form.get(key);
  return typeof value === 'string' ? value.trim() : '';
}

function readFields(form: FormData) {
  const type = text(form, 'tipo');
  const raw = text(form, 'cantidad');
  const reason = text(form, 'motivo');
  const version = text(form, 'version');
  const requestId = text(form, 'request_id');
  if (!['entrada', 'salida', 'ajuste'].includes(type) ||
      !/^[0-9]{1,10}$/.test(raw) || reason.length < 5 || reason.length > 500 ||
      !/^[0-9a-f]{32}$/.test(version) || !uuid.test(requestId)) return null;
  const quantity = Number(raw);
  if (!Number.isInteger(quantity) || quantity > 2147483647 ||
      quantity < (type === 'ajuste' ? 0 : 1)) return null;
  return {
    p_tipo: type,
    p_cantidad: quantity,
    p_motivo: reason,
    p_version: version,
    p_clave_idempotencia: requestId,
  };
}

function mutationError(code?: string): InventoryFormState {
  if (code === '42501') notFound();
  if (code === '22023') return { status: 'invalid' };
  if (code === '23505') return { status: 'duplicate' };
  if (code === '23514') return { status: 'protected' };
  if (code === '40001') return { status: 'conflict' };
  if (code === '55P03' || code === '40P01') return { status: 'busy' };
  return { status: 'error' };
}

export async function registerAdminInventoryMovement(
  _previous: InventoryFormState,
  form: FormData,
): Promise<InventoryFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const productId = text(form, 'product_id').toLowerCase();
  const variantId = text(form, 'variant_id').toLowerCase();
  const fields = readFields(form);
  if (!fields || !uuid.test(productId) || !uuid.test(variantId)) return { status: 'invalid' };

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
      products[0].id !== productId || typeof products[0].slug !== 'string') notFound();

  // No comparar la version antes de la RPC: un reintento identico puede
  // devolver el movimiento ya confirmado aun si el inventario cambio.
  const { data, error } = await supabase.rpc('registrar_movimiento_inventario_admin', {
    p_variante_id: variantId, ...fields,
  });
  if (error) return mutationError(error.code);
  if (typeof data !== 'string' || !uuid.test(data)) return { status: 'error' };

  for (const lang of ['es', 'en']) {
    revalidatePath(`/${lang}/admin`);
    revalidatePath(`/${lang}/admin/productos`);
    revalidatePath(`/${lang}/admin/productos/${productId}/variantes/${variantId}/editar`);
    revalidatePath(`/${lang}/admin/productos/${productId}/variantes/${variantId}/inventario`);
    revalidatePath(`/${lang}/tienda`);
    revalidatePath(`/${lang}/tienda/${products[0].slug}`);
    revalidatePath(`/${lang}`);
  }
  redirect(`/${locale}/admin/productos/${productId}/variantes/${variantId}/inventario`);
}

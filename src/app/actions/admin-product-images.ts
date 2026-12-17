'use server';

import { randomUUID } from 'node:crypto';
import { notFound, redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { requireAdminPanel } from '@/lib/admin-auth';
import { createCommerceClient } from '@/utils/supabase/commerce-client';
import { parseProductGallery } from '@/lib/admin-product-gallery';
import { prepareProductImage } from '@/lib/product-image-processing';
import { usesLocalProductImages } from '@/lib/product-image-url';
import {
  isProductImagePath, GALLERY_VERSION, PRODUCT_UUID, PRODUCT_IMAGE_COUNT_LIMIT, PRODUCT_IMAGE_INPUT_LIMIT,
  PRODUCT_IMAGE_MIME_TYPES,
} from '@/lib/product-image-rules';

export interface GalleryFormState {
  status: 'idle' | 'invalid' | 'invalidFile' | 'protected' | 'full' | 'conflict' | 'busy' | 'error' | 'unconfirmed' | 'retryError' | 'uploadUnconfirmed' | 'uploadCleanupError';
}

function text(form: FormData, key: string): string {
  const value = form.get(key);
  return typeof value === 'string' ? value.trim() : '';
}

function mutationError(code?: string): GalleryFormState {
  if (code === '42501') notFound();
  if (code === '22023') return { status: 'invalid' };
  if (code === '23514') return { status: 'protected' };
  if (code === '40001') return { status: 'conflict' };
  if (code === '55P03' || code === '40P01') return { status: 'busy' };
  return { status: 'error' };
}

function refreshGallery(productId: string, slug: string) {
  for (const lang of ['es', 'en']) {
    revalidatePath('/' + lang + '/admin');
    revalidatePath('/' + lang + '/admin/productos');
    revalidatePath('/' + lang + '/admin/productos/' + productId + '/imagenes');
    revalidatePath('/' + lang + '/admin/productos/' + productId + '/publicar');
    revalidatePath('/' + lang + '/tienda');
    revalidatePath('/' + lang + '/tienda/' + slug);
    revalidatePath('/' + lang);
  }
}

function finish(locale: string, productId: string, slug: string): never {
  refreshGallery(productId, slug);
  redirect('/' + locale + '/admin/productos/' + productId + '/imagenes');
}

export async function uploadAdminProductImage(
  _previous: GalleryFormState, form: FormData,
): Promise<GalleryFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!usesLocalProductImages()) notFound();
  const productId = text(form, 'product_id').toLowerCase();
  const version = text(form, 'version');
  const altEs = text(form, 'alt_es');
  const altEn = text(form, 'alt_en');
  if (!PRODUCT_UUID.test(productId) || !GALLERY_VERSION.test(version) ||
      altEs.length > 200 || altEn.length > 200) return { status: 'invalid' };
  const file = form.get('image');
  if (form.getAll('image').length !== 1 || !(file instanceof File) || file.size < 1 ||
      file.size > PRODUCT_IMAGE_INPUT_LIMIT ||
      !PRODUCT_IMAGE_MIME_TYPES.some(mime => mime === file.type)) return { status: 'invalidFile' };

  const { data: rows, error: readError } = await supabase.rpc('obtener_imagenes_producto_admin', {
    p_producto_id: productId,
  });
  if (readError) return mutationError(readError.code);
  const gallery = parseProductGallery(rows, productId);
  if (!gallery) notFound();
  if (gallery.estado === 'archivado') return { status: 'protected' };
  if (gallery.version !== version) return { status: 'conflict' };
  if (gallery.imagenes.length >= PRODUCT_IMAGE_COUNT_LIMIT) return { status: 'full' };

  const buffer = await prepareProductImage(file);
  if (!buffer) return { status: 'invalidFile' };
  // Volver a verificar el permiso tras decodificar; la RPC vuelve a
  // comprobarlo bajo su propia transaccion cuando registra la imagen.
  const { data: allowed, error: permissionError } = await supabase.rpc('es_administrador_panel');
  if (permissionError || allowed !== true) notFound();

  // La intencion se confirma antes de solicitar cualquier escritura fisica.
  const uploadId = randomUUID();
  const path = productId + '/' + uploadId + '.webp';
  const ids = { p_producto_id: productId, p_carga_id: uploadId };
  let started;
  try {
    started = await supabase.rpc('iniciar_carga_imagen_producto_admin', {
      ...ids, p_alt_es: altEs || null, p_alt_en: altEn || null, p_version: version,
    });
  } catch {
    // Una intencion incierta no autoriza enviar el archivo.
    return { status: 'uploadUnconfirmed' };
  }
  if (started.error?.code) return mutationError(started.error.code);
  if (started.error || started.data !== path) return { status: 'uploadUnconfirmed' };

  try {
    const uploaded = await createCommerceClient().storage.from('productos').upload(path, buffer, {
      contentType: 'image/webp', upsert: false, cacheControl: '0',
    });
    if (uploaded.data && uploaded.data.path !== path) {
      // No usar rutas inesperadas ni intentar borrar objetos sin intencion.
      console.error('[Gallery] Respuesta de carga inesperada:', uploadId);
      return { status: 'uploadUnconfirmed' };
    }
  } catch {
    // La respuesta pudo perderse despues de que Storage guardara el objeto.
    // La RPC de finalizacion comprueba que el archivo exista y sea WebP.
  }

  let result;
  try {
    result = await supabase.rpc('finalizar_carga_imagen_producto_admin', ids);
  } catch {
    // No asumir que se revirtio la vinculacion cuando falla el transporte.
  }
  if (result?.error?.code === '42501') notFound();
  if (!result?.error && typeof result?.data === 'string' && PRODUCT_UUID.test(result.data)) {
    finish(locale, productId, gallery.slug);
  }

  // Si la respuesta de finalizacion se perdio, comprobar el catalogo.
  // Si permanece incierta, la intencion permite recuperarla posteriormente.
  let linked = false;
  try {
    const current = await supabase.rpc('obtener_imagenes_producto_admin', {
      p_producto_id: productId,
    });
    if (!current.error && parseProductGallery(current.data, productId)?.imagenes.some(image => image.ruta === path)) {
      linked = true;
    }
  } catch {
    // El registro duradero conserva la ruta. Ninguna eliminacion directa.
  }
  if (linked) finish(locale, productId, gallery.slug);

  refreshGallery(productId, gallery.slug);
  console.error('[Gallery] Carga pendiente de confirmacion:', uploadId);
  return { status: 'uploadUnconfirmed' };
}

export async function reorderAdminProductImages(
  _previous: GalleryFormState, form: FormData,
): Promise<GalleryFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!usesLocalProductImages()) notFound();
  const productId = text(form, 'product_id').toLowerCase();
  const version = text(form, 'version');
  const raw = text(form, 'order');
  if (!PRODUCT_UUID.test(productId) || !GALLERY_VERSION.test(version) || raw.length > 350) {
    return { status: 'invalid' };
  }
  let order: unknown;
  try { order = JSON.parse(raw); } catch { return { status: 'invalid' }; }
  if (!Array.isArray(order) || order.length < 1 || order.length > PRODUCT_IMAGE_COUNT_LIMIT ||
      !order.every(id => typeof id === 'string' && PRODUCT_UUID.test(id)) ||
      new Set(order).size !== order.length) return { status: 'invalid' };

  const { data: rows, error: readError } = await supabase.rpc('obtener_imagenes_producto_admin', {
    p_producto_id: productId,
  });
  if (readError) return mutationError(readError.code);
  const gallery = parseProductGallery(rows, productId);
  if (!gallery) notFound();
  if (gallery.estado === 'archivado') return { status: 'protected' };
  if (gallery.version !== version) return { status: 'conflict' };

  const { data, error } = await supabase.rpc('reordenar_imagenes_producto_admin', {
    p_producto_id: productId, p_imagenes: order, p_version: version,
  });
  if (error) return mutationError(error.code);
  if (data !== productId) return { status: 'unconfirmed' };
  finish(locale, productId, gallery.slug);
}

export async function removeGalleryPhoto(
  _previous: GalleryFormState, form: FormData,
): Promise<GalleryFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!usesLocalProductImages()) notFound();
  const productId = text(form, 'product_id');
  const imageId = text(form, 'image_id');
  const version = text(form, 'version');
  const mode = text(form, 'mode');
  if (!PRODUCT_UUID.test(productId) || !PRODUCT_UUID.test(imageId) ||
      (mode !== 'retry' && mode !== 'remove') ||
      (mode === 'remove' && (!GALLERY_VERSION.test(version) || form.get('confirm') !== 'yes'))) {
    return { status: 'invalid' };
  }
  const ids = { p_producto_id: productId, p_imagen_id: imageId };
  const current = await supabase.rpc('obtener_imagenes_producto_admin', { p_producto_id: productId });
  if (current.error) return mutationError(current.error.code);
  const gallery = parseProductGallery(current.data, productId);
  if (!gallery) notFound();
  if (mode === 'remove') {
    if (gallery.version !== version) return { status: 'conflict' };
    if (gallery.estado === 'archivado' || !gallery.imagenes.some(photo => photo.id === imageId)) {
      return { status: 'protected' };
    }
    const result = await supabase.rpc('retirar_imagen_producto_admin', { ...ids, p_version: version });
    if (result.error && result.error.code) return mutationError(result.error.code);
    // Una respuesta ambigua solo permite continuar si existe el registro de baja.
  }
  let complete = false;
  try {
    const receipt = await supabase.rpc('obtener_baja_imagen_producto_admin', ids);
    const row = !receipt.error && Array.isArray(receipt.data) && receipt.data.length === 1
      ? receipt.data[0] : null;
    if (row?.producto_id === productId && row.imagen_id === imageId &&
        typeof row.ruta === 'string' && isProductImagePath(productId, row.ruta) &&
        typeof row.archivo_existe === 'boolean') {
      if (row.pendiente === true) {
        if (row.archivo_existe) {
          await createCommerceClient().storage.from('productos').remove([row.ruta]);
        }
        // La RPC comprueba la ausencia incluso si Storage devolvio un error.
        const check = await supabase.rpc('confirmar_limpieza_imagen_producto_admin', ids);
        complete = !check.error && check.data === imageId;
      } else if (row.pendiente === false && !row.archivo_existe) {
        complete = true;
      }
    }
  } catch {
    // Conservar la baja pendiente para reintentar desde la galeria.
  }
  if (!complete) {
    refreshGallery(productId, gallery.slug);
    return { status: 'retryError' };
  }
  finish(locale, productId, gallery.slug);
}


export async function cleanInterruptedProductUpload(
  _previous: GalleryFormState, form: FormData,
): Promise<GalleryFormState> {
  const locale = form.get('locale') === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!usesLocalProductImages()) notFound();
  const productId = text(form, 'product_id');
  const uploadId = text(form, 'upload_id');
  if (!PRODUCT_UUID.test(productId) || !PRODUCT_UUID.test(uploadId) || form.get('confirm') !== 'yes') {
    return { status: 'invalid' };
  }
  const ids = { p_producto_id: productId, p_carga_id: uploadId };
  const current = await supabase.rpc('obtener_imagenes_producto_admin', { p_producto_id: productId });
  if (current.error) return mutationError(current.error.code);
  const gallery = parseProductGallery(current.data, productId);
  if (!gallery) notFound();

  // No borrar nada antes de recibir la confirmacion del descarte duradero.
  // Tambien funciona para productos archivados.
  let receipt;
  try {
    receipt = await supabase.rpc('preparar_limpieza_carga_admin', ids);
  } catch {
    refreshGallery(productId, gallery.slug);
    return { status: 'uploadCleanupError' };
  }
  if (receipt.error?.code) return mutationError(receipt.error.code);
  const row = !receipt.error && Array.isArray(receipt.data) && receipt.data.length === 1
    ? receipt.data[0] : null;
  const path = productId + '/' + uploadId + '.webp';
  if (!row || row.producto_id !== productId || row.carga_id !== uploadId ||
      row.ruta !== path || !isProductImagePath(productId, path) ||
      typeof row.archivo_existe !== 'boolean') {
    refreshGallery(productId, gallery.slug);
    return { status: 'uploadCleanupError' };
  }

  if (row.archivo_existe) {
    try {
      await createCommerceClient().storage.from('productos').remove([path]);
    } catch {
      // Una eliminacion pudo ocurrir aun cuando se perdio su respuesta.
    }
  }
  let confirmed;
  try {
    confirmed = await supabase.rpc('confirmar_limpieza_carga_admin', ids);
  } catch {
    // Conservar la intencion sellada para reintentos.
  }
  if (confirmed?.error?.code === '42501') notFound();
  if (!confirmed?.error && confirmed?.data === uploadId) finish(locale, productId, gallery.slug);

  refreshGallery(productId, gallery.slug);
  return { status: 'uploadCleanupError' };
}

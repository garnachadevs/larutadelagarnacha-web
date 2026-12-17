import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import { parseProductGallery } from '@/lib/admin-product-gallery';
import { PRODUCT_UUID } from '@/lib/product-image-rules';
import { localProductImageSrc, usesLocalProductImages } from '@/lib/product-image-url';
import AdminShell from '../../../AdminShell';
import { RetryPhoto, GalleryOrderForm, UploadGalleryForm, UploadCleanupPanel, type PendingUploadCleanup } from '../../GalleryForms';

export const dynamic = 'force-dynamic';
export const revalidate = 0;
export const runtime = 'nodejs';

interface Props { params: Promise<{ locale: string; productId: string }> }

export default async function AdminProductGalleryPage({ params }: Props) {
  const { locale: rawLocale, productId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!usesLocalProductImages() || !PRODUCT_UUID.test(productId)) notFound();

  const { data, error } = await supabase.rpc('obtener_imagenes_producto_admin', { p_producto_id: productId });
  if (error) notFound();
  const gallery = parseProductGallery(data, productId);
  if (!gallery) notFound();
  const t = await getTranslations({ locale, namespace: 'AdminProductGallery' });
  const name = locale === 'en' ? gallery.nombre_en || gallery.nombre_es : gallery.nombre_es;
  const editable = gallery.estado !== 'archivado';
  const images = gallery.imagenes.map((image, index) => {
    const alt = locale === 'en' ? image.alt_en || image.alt_es : image.alt_es;
    return {
      id: image.id,
      src: localProductImageSrc(productId, image.ruta) || '/brand/product-placeholder.svg',
      alt: alt || name,
      label: alt || t('photo', { number: index + 1 }),
    };
  });
  const queue = await supabase.rpc('listar_bajas_imagenes_producto_admin', {
    p_producto_id: productId, p_limite: 1, p_desplazamiento: 0,
  });
  const oldest = Array.isArray(queue.data) ? queue.data[0] : null;
  const uploads = await supabase.rpc('listar_cargas_limpieza_admin', {
    p_producto_id: productId, p_limite: 1, p_desplazamiento: 0,
  });
  const uploadRows: unknown = uploads.data;
  let uploadQueueUnavailable = Boolean(uploads.error) || !Array.isArray(uploadRows) || uploadRows.length > 1;
  let pendingUpload: PendingUploadCleanup | null = null;
  if (!uploadQueueUnavailable && Array.isArray(uploadRows) && uploadRows.length === 1) {
    const item = uploadRows[0];
    const count = Number(item?.total_pendientes);
    if (item?.producto_id === productId && typeof item.carga_id === 'string' &&
        PRODUCT_UUID.test(item.carga_id) && item.ruta === productId + '/' + item.carga_id + '.webp' &&
        typeof item.archivo_existe === 'boolean' && Number.isSafeInteger(count) && count > 0) {
      pendingUpload = { id: item.carga_id, hasFile: item.archivo_existe, count };
    } else {
      uploadQueueUnavailable = true;
    }
  }
  const common = { locale, productId, version: gallery.version };
  return (
    <AdminShell locale={locale} active="products">
      <div className="space-y-6">
        <div>
          <Link href={'/' + locale + '/admin/productos'} className="text-sm font-bold text-orange-700 hover:underline">{t('back')}</Link>
          <h1 className="mt-3 text-3xl font-black text-zinc-900">{t('title')}</h1>
          <p className="mt-2 text-zinc-600">{name}</p>
        </div>
        {!editable && <p className="rounded-xl bg-zinc-100 p-4 text-sm text-zinc-600">{t('protected')}</p>}
        {queue.error || !Array.isArray(queue.data) ? (
          <p role="alert" className="rounded-xl bg-amber-50 p-4 text-amber-950">{t('queueError')}</p>
        ) : oldest ? (
          <RetryPhoto key={oldest.imagen_id} {...common} imageId={oldest.imagen_id} count={Number(oldest.total_pendientes)} />
        ) : null}
        {editable && <UploadGalleryForm key={'upload-' + gallery.version} {...common} count={images.length} />}
        <GalleryOrderForm key={'order-' + gallery.version} {...common} images={images} editable={editable} />
        <UploadCleanupPanel key={'cleanup-' + (pendingUpload?.id ?? 'none')} {...common}
          item={pendingUpload} unavailable={uploadQueueUnavailable} />
      </div>
    </AdminShell>
  );
}

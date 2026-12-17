import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import { PRODUCT_UUID, GALLERY_VERSION } from '@/lib/product-image-rules';
import AdminShell from '../../../AdminShell';
import ArchiveForm from './ArchiveForm';

export const dynamic = 'force-dynamic';

export default async function ArchivePage({ params }: {
  params: Promise<{ locale: string; productId: string }>;
}) {
  const { locale: raw, productId } = await params;
  const locale = raw === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!PRODUCT_UUID.test(productId)) notFound();
  const t = await getTranslations({ locale, namespace: 'AdminProducts' });
  const { data, error } = await supabase.rpc('obtener_archivo_producto_admin', { p_producto_id: productId });
  const product = Array.isArray(data) && data.length === 1 ? data[0] : null;
  if (error || !product || product.id !== productId || !GALLERY_VERSION.test(product.version) ||
      !['archivado', 'publicado', 'borrador'].includes(product.estado)) notFound();
  const restore = product.estado === 'archivado';
  const blocked = Number(product.reservadas) !== 0 || product.pedido_activo !== false;
  const name = locale === 'en' ? product.nombre_en || product.nombre_es : product.nombre_es;
  return (
    <AdminShell locale={locale} active="products">
      <section className="max-w-2xl space-y-5 rounded-2xl border border-zinc-200 bg-white p-6 text-zinc-900 shadow-sm">
        <h1 className="text-2xl font-black">{t(restore ? 'restoreItem' : 'archiveItem')}</h1>
        <div className="break-words rounded-xl bg-zinc-50 p-4">
          <h2 className="text-lg font-bold">{name}</h2>
          <p className="text-sm text-zinc-600">{product.slug}</p>
        </div>
        <p>{t(restore ? 'restoreNotice' : product.estado === 'publicado' ? 'archiveVisible' : 'archiveDraft')}</p>
        <p className="text-sm text-zinc-700">{t('archiveKeep')}</p>
        {blocked ? (
          <div className="space-y-4">
            <p role="alert" className="rounded-xl bg-amber-50 p-4 text-amber-950">{t('archiveBlocked')}</p>
            <Link className="inline-block font-bold text-orange-800 underline" href={'/' + locale + '/admin/productos'}>{t('archiveCancel')}</Link>
          </div>
        ) : (
          <ArchiveForm key={product.version} locale={locale} productId={productId} version={product.version} restore={restore} />
        )}
      </section>
    </AdminShell>
  );
}

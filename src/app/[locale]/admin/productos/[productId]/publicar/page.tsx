import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import type { ProductPublication } from '@/app/actions/admin-product-publication';
import AdminShell from '../../../AdminShell';
import ProductStateConfirmForm from '../../ProductStateConfirmForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string; productId: string }>;
}

export default async function PublishProductPage({ params }: Props) {
  const { locale: rawLocale, productId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(productId)) notFound();

  const { data, error } = await supabase.rpc('obtener_publicacion_producto_admin', { p_producto_id: productId });
  if (error?.code === '42501') notFound();
  const t = await getTranslations({ locale, namespace: 'AdminProductPublication' });
  const base = `/${locale}/admin/productos`;
  const backClass = 'inline-block rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50';

  if (error || !Array.isArray(data)) {
    return (
      <AdminShell locale={locale} active="products">
        <div className="space-y-4">
          <h1 className="text-3xl font-black text-zinc-900">{t('publish')}</h1>
          <p role="alert" className="rounded-xl bg-red-50 p-4 text-sm text-red-800">{t('loadError')}</p>
          <Link href={base} className={backClass}>{t('back')}</Link>
        </div>
      </AdminShell>
    );
  }
  if (data.length !== 1) notFound();
  const product = data[0] as ProductPublication;
  if (product.id !== productId.toLowerCase() || product.estado !== 'borrador' ||
      !/^[0-9a-f]{32}$/.test(product.version)) notFound();

  const total = Number(product.variantes_total);
  const active = Number(product.variantes_activas);
  const missing = Number(product.activas_sin_inventario);
  const available = Number(product.activas_con_disponibilidad);
  const units = Number(product.unidades_disponibles);
  const images = Number(product.imagenes_total);
  const validCounts = [total, active, missing, available, units, images].every(
    count => Number.isSafeInteger(count) && count >= 0
  );
  const canPublish = validCounts && product.puede_publicar === true;
  const blocker = !validCounts ? 'loadError'
    : total === 0 ? 'noVariants'
    : active === 0 ? 'noActive'
    : missing > 0 ? 'missingActiveInventory'
    : available === 0 ? 'noAvailable'
    : 'protected';
  const number = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX');

  return (
    <AdminShell locale={locale} active="products">
      <div className="space-y-6">
        <header className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0">
            <h1 className="text-3xl font-black text-zinc-900">{t('publish')}</h1>
            <p className="mt-2 break-words text-zinc-600">{locale === 'en' ? product.nombre_en || product.nombre_es : product.nombre_es}</p>
          </div>
          <Link href={base} className={backClass}>{t('back')}</Link>
        </header>

        <section className="space-y-4 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-lg font-black text-zinc-900">{t('publicationSummary')}</h2>
            <span className="rounded-full bg-amber-50 px-3 py-1 text-xs font-bold text-amber-800">{t('draft')}</span>
          </div>
          {validCounts && (
            <dl className="grid grid-cols-2 gap-3 md:grid-cols-3">
              {([
                ['variants', total], ['activeVariants', active], ['availableVariants', available],
                ['availableUnits', units], ['images', images],
              ] as const).map(([label, count]) => (
                <div key={label} className="rounded-xl bg-zinc-50 p-4">
                  <dt className="text-xs text-zinc-600">{t(label)}</dt>
                  <dd className="break-all text-xl font-black text-zinc-900">{number.format(count)}</dd>
                </div>
              ))}
            </dl>
          )}
          {validCounts && images === 0 && (
            <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t('noImagesNotice')}</p>
          )}
          {canPublish ? (
            <p className="rounded-xl bg-green-50 p-4 text-sm text-green-800">{t('publishNotice')}</p>
          ) : (
            <p role="alert" className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t(blocker)}</p>
          )}
        </section>
        {canPublish && (
          <ProductStateConfirmForm key={product.version} locale={locale} mode="publish"
            productId={product.id} version={product.version} />
        )}
      </div>
    </AdminShell>
  );
}

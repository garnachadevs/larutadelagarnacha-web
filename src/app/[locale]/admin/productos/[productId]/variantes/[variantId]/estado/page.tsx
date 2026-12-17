import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import type { EditableVariant } from '@/app/actions/admin-product-variants';
import type { ProductPublication } from '@/app/actions/admin-product-publication';
import AdminShell from '../../../../../AdminShell';
import ProductStateConfirmForm from '../../../../ProductStateConfirmForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string; productId: string; variantId: string }>;
}

export default async function VariantStatePage({ params }: Props) {
  const { locale: rawLocale, productId, variantId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  if (!uuid.test(productId) || !uuid.test(variantId)) notFound();

  const { data, error } = await supabase.rpc('obtener_variante_admin', { p_variante_id: variantId });
  if (error?.code === '42501') notFound();
  const t = await getTranslations({ locale, namespace: 'AdminProductPublication' });
  const base = `/${locale}/admin/productos`;
  const backClass = 'inline-block rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50';

  if (error || !Array.isArray(data)) {
    return (
      <AdminShell locale={locale} active="products">
        <div className="space-y-4">
          <h1 className="text-3xl font-black text-zinc-900">{t('variantState')}</h1>
          <p role="alert" className="rounded-xl bg-red-50 p-4 text-sm text-red-800">{t('loadError')}</p>
          <Link href={base} className={backClass}>{t('back')}</Link>
        </div>
      </AdminShell>
    );
  }
  if (data.length !== 1) notFound();
  const variant = data[0] as EditableVariant;
  if (variant.id !== variantId.toLowerCase() || variant.producto_id !== productId.toLowerCase() ||
      !['borrador', 'publicado'].includes(variant.estado_producto) ||
      !/^[0-9a-f]{32}$/.test(variant.version)) notFound();

  const { data: products, error: productError } = await supabase.rpc('obtener_publicacion_producto_admin', {
    p_producto_id: variant.producto_id,
  });
  if (productError?.code === '42501') notFound();
  const product = Array.isArray(products) && products.length === 1 && !productError
    ? products[0] as ProductPublication : null;
  const active = product ? Number(product.variantes_activas) : -1;
  const missing = product ? Number(product.activas_sin_inventario) : -1;
  const validProduct = Boolean(product && product.id === variant.producto_id &&
    product.estado === variant.estado_producto && Number.isSafeInteger(active) &&
    Number.isSafeInteger(missing) && active >= missing && missing >= 0);

  const noInventory = !variant.inventario_registrado || variant.existencias === null ||
    variant.reservadas === null || variant.disponibles === null;
  const reserved = variant.reservadas ?? 0;
  const available = variant.disponibles ?? 0;
  const lastActive = variant.activo && variant.estado_producto === 'publicado' && active - missing <= 1;
  const blocker = !validProduct ? 'loadError'
    : noInventory ? 'missingInventory'
    : variant.activo && reserved > 0 ? 'hasReservations'
    : lastActive ? 'lastActive'
    : !variant.activo && available <= 0 ? 'noStock'
    : null;
  const mode = variant.activo ? 'deactivate' : 'activate';
  const money = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    style: 'currency', currency: 'MXN', currencyDisplay: 'code',
  });

  return (
    <AdminShell locale={locale} active="products">
      <div className="space-y-6">
        <header className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0">
            <h1 className="text-3xl font-black text-zinc-900">{t(mode)}</h1>
            <p className="mt-2 break-words text-zinc-600">{locale === 'en' ? variant.nombre_en || variant.nombre_es : variant.nombre_es}</p>
          </div>
          <Link href={base} className={backClass}>{t('back')}</Link>
        </header>

        <section className="space-y-4 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6">
          <div className="flex flex-wrap items-start justify-between gap-3">
            <div>
              <h2 className="break-all text-lg font-black text-zinc-900">{variant.sku}</h2>
              <p className="mt-1 text-sm text-zinc-500">
                {variant.talla === 'unica' ? t('oneSize') : variant.talla} · {variant.color === 'sin_color' ? t('noColor') : variant.color}
              </p>
            </div>
            <div className="text-right">
              <p className="font-bold text-orange-600">{money.format(variant.precio_centavos / 100)}</p>
              <span className={`inline-block rounded-full px-3 py-1 text-xs font-bold ${variant.activo ? 'bg-green-50 text-green-700' : 'bg-zinc-100 text-zinc-600'}`}>
                {t(variant.activo ? 'active' : 'inactive')}
              </span>
            </div>
          </div>

          {!noInventory && (
            <dl className="grid grid-cols-3 gap-3">
              {([
                ['stock', variant.existencias], ['reserved', variant.reservadas], ['available', variant.disponibles],
              ] as const).map(([label, count]) => (
                <div key={label} className="rounded-xl bg-zinc-50 p-3 sm:p-4">
                  <dt className="text-xs text-zinc-600">{t(label)}</dt>
                  <dd className="break-all text-xl font-black text-zinc-900">{count}</dd>
                </div>
              ))}
            </dl>
          )}

          {blocker ? (
            <p role="alert" className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t(blocker)}</p>
          ) : (
            <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">
              {t(mode === 'deactivate' ? 'deactivateNotice' : variant.estado_producto === 'borrador' ? 'activateDraftNotice' : 'activatePublishedNotice')}
            </p>
          )}
        </section>
        {!blocker && (
          <ProductStateConfirmForm key={`${variant.version}:${product?.version}`}
            locale={locale} mode={mode} productId={variant.producto_id}
            variantId={variant.id} version={variant.version} />
        )}
      </div>
    </AdminShell>
  );
}

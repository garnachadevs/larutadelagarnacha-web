import { randomUUID } from 'node:crypto';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import type { EditableVariant } from '@/app/actions/admin-product-variants';
import AdminShell from '../../../../../AdminShell';
import InventoryForm from '../../../../InventoryForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const PAGE_SIZE = 20;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

interface Props {
  params: Promise<{ locale: string; productId: string; variantId: string }>;
  searchParams: Promise<{ page?: string | string[] }>;
}

interface Movement {
  id: string;
  variante_id: string;
  actor_id: string;
  sku: string;
  tipo: 'entrada' | 'salida' | 'ajuste';
  cantidad: number;
  motivo: string;
  existencias_anteriores: number;
  existencias_nuevas: number;
  reservadas: number;
  delta: number;
  fecha: string;
  total_movimientos: number | string;
}

// La clave nace en el servidor y se conserva durante todos los reintentos
// del mismo formulario. Una nueva lectura dinamica produce una clave nueva.
function issueRequestId() {
  return randomUUID();
}

export default async function AdminInventoryPage({ params, searchParams }: Props) {
  const { locale: rawLocale, productId, variantId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!uuid.test(productId) || !uuid.test(variantId)) notFound();

  const { data, error } = await supabase.rpc('obtener_variante_admin', { p_variante_id: variantId });
  if (error?.code === '42501') notFound();
  const t = await getTranslations({ locale, namespace: 'AdminInventory' });
  const base = `/${locale}/admin/productos`;
  const linkClass = 'inline-block rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50';

  if (error || !Array.isArray(data)) {
    return (
      <AdminShell locale={locale} active="products">
        <div className="space-y-4">
          <h1 className="text-3xl font-black text-zinc-900">{t('title')}</h1>
          <p role="alert" className="rounded-xl bg-red-50 p-4 text-sm text-red-800">{t('loadError')}</p>
          <Link href={base} className={linkClass}>{t('back')}</Link>
        </div>
      </AdminShell>
    );
  }
  if (data.length !== 1) notFound();
  const variant = data[0] as EditableVariant;
  if (variant.id !== variantId.toLowerCase() || variant.producto_id !== productId.toLowerCase() ||
      !/^[0-9a-f]{32}$/.test(variant.version)) notFound();

  const { page: pageParam } = await searchParams;
  const parsed = typeof pageParam === 'string' && /^[1-9][0-9]{0,3}$/.test(pageParam)
    ? Number(pageParam) : 1;
  const page = parsed <= 5001 ? parsed : 1;
  const { data: history, error: historyError } = await supabase.rpc('listar_movimientos_inventario_admin', {
    p_variante_id: variant.id, p_limite: PAGE_SIZE, p_desplazamiento: (page - 1) * PAGE_SIZE,
  });
  if (historyError?.code === '42501') notFound();

  const movements = Array.isArray(history) && !historyError ? history as Movement[] : [];
  const total = movements.length ? Number(movements[0].total_movimientos) : 0;
  const historyFailed = Boolean(historyError || !Array.isArray(history) || !Number.isSafeInteger(total) ||
    total < 0 || (movements.length > 0 && total < (page - 1) * PAGE_SIZE + movements.length));
  const pageCount = Math.min(5001, Math.max(1, Math.ceil(total / PAGE_SIZE)));
  const href = `${base}/${variant.producto_id}/variantes/${variant.id}/inventario`;
  const pageLink = (value: number) => value === 1 ? href : `${href}?page=${value}`;
  const date = new Intl.DateTimeFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    dateStyle: 'medium', timeStyle: 'short', timeZone: 'America/Mexico_City',
  });
  const number = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX');
  const stock = variant.existencias;
  const reserved = variant.reservadas;
  const available = variant.disponibles;
  const canWrite = ['borrador', 'publicado'].includes(variant.estado_producto)
    && variant.inventario_registrado && stock !== null && reserved !== null && available !== null;
  const requestId = canWrite && !historyFailed ? issueRequestId() : '';

  return (
    <AdminShell locale={locale} active="products">
      <div className="space-y-6">
        <header className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0">
            <h1 className="text-3xl font-black text-zinc-900">{t('title')}</h1>
            <p className="mt-2 break-words text-zinc-700">{locale === 'en' ? variant.nombre_en || variant.nombre_es : variant.nombre_es}</p>
            <p className="mt-1 break-all text-sm text-zinc-500">{variant.sku}</p>
          </div>
          <Link href={base} className={linkClass}>{t('back')}</Link>
        </header>

        {variant.inventario_registrado && (
          <div className="rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6">
            <div className="mb-4 flex flex-wrap items-center justify-between gap-2">
              <h2 className="font-bold text-zinc-900">{t('currentStock')}</h2>
              <span className={`rounded-full px-3 py-1 text-xs font-bold ${variant.activo ? 'bg-green-50 text-green-700' : 'bg-zinc-100 text-zinc-600'}`}>
                {t(variant.activo ? 'active' : 'inactive')}
              </span>
            </div>
            <dl className="grid grid-cols-3 gap-3">
              {([
                ['stock', stock], ['reserved', reserved], ['available', available],
              ] as const).map(([label, count]) => (
                <div key={label} className="rounded-xl bg-zinc-50 p-3 sm:p-4">
                  <dt className="text-xs text-zinc-600">{t(label)}</dt>
                  <dd className="break-all text-xl font-black text-zinc-900">{count === null ? '—' : number.format(count)}</dd>
                </div>
              ))}
            </dl>
          </div>
        )}

        {!variant.inventario_registrado && <p role="alert" className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t('missingInventory')}</p>}
        {variant.estado_producto === 'archivado' && <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t('archived')}</p>}

        {canWrite && !historyFailed && stock !== null && reserved !== null && (
          <InventoryForm key={requestId} locale={locale} productId={variant.producto_id}
            variantId={variant.id} version={variant.version} requestId={requestId}
            stock={stock} reserved={reserved} />
        )}

        <section className="space-y-4 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6">
          <div>
            <h2 className="text-xl font-black text-zinc-900">{t('historyTitle')}</h2>
            <p className="mt-1 text-sm text-zinc-500">{t('historyNotice')}</p>
          </div>

          {historyFailed ? (
            <p role="alert" className="rounded-xl bg-red-50 p-4 text-sm text-red-800">{t('historyError')}</p>
          ) : movements.length ? (
            <>
              <ul className="space-y-3">
                {movements.map(movement => (
                  <li key={movement.id} className="space-y-3 rounded-xl border border-zinc-200 p-4">
                    <div className="flex flex-wrap items-start justify-between gap-2">
                      <div>
                        <p className="font-bold text-zinc-900">{t(movement.tipo)}</p>
                        <p className="mt-0.5 text-xs text-zinc-500">{date.format(new Date(movement.fecha))} · CDMX</p>
                      </div>
                      <p className={`text-lg font-black tabular-nums ${movement.delta > 0 ? 'text-green-700' : 'text-red-700'}`}>
                        {movement.delta > 0 ? '+' : ''}{number.format(movement.delta)}
                      </p>
                    </div>
                    <p className="whitespace-pre-wrap break-words text-sm text-zinc-800">{movement.motivo}</p>
                    <dl className="grid grid-cols-2 gap-2 sm:grid-cols-3">
                      <div className="rounded-lg bg-zinc-50 p-2.5">
                        <dt className="text-xs text-zinc-600">{t('previousStock')}</dt>
                        <dd className="font-bold text-zinc-900">{number.format(movement.existencias_anteriores)}</dd>
                      </div>
                      <div className="rounded-lg bg-zinc-50 p-2.5">
                        <dt className="text-xs text-zinc-600">{t('newStock')}</dt>
                        <dd className="font-bold text-zinc-900">{number.format(movement.existencias_nuevas)}</dd>
                      </div>
                      <div className="rounded-lg bg-zinc-50 p-2.5">
                        <dt className="text-xs text-zinc-600">{t('reserved')}</dt>
                        <dd className="font-bold text-zinc-900">{number.format(movement.reservadas)}</dd>
                      </div>
                    </dl>
                    {movement.sku !== variant.sku && <p className="break-all text-xs text-zinc-500">SKU: {movement.sku}</p>}
                    <p className="break-all text-xs text-zinc-500">{t('actorId')}: {movement.actor_id}</p>
                  </li>
                ))}
              </ul>
              <nav aria-label={t('pagination')} className="flex flex-wrap items-center justify-between gap-3">
                <p className="text-sm text-zinc-500">{t('pageInfo', { page, pages: pageCount })}</p>
                <div className="flex flex-wrap gap-2">
                  {page > 1 && <Link href={pageLink(page - 1)} className={linkClass}>{t('previous')}</Link>}
                  {page < pageCount && <Link href={pageLink(page + 1)} className={linkClass}>{t('next')}</Link>}
                </div>
              </nav>
            </>
          ) : (
            <div className="space-y-2">
              <p className="text-sm text-zinc-500">{t(page === 1 ? 'noMovements' : 'emptyPage')}</p>
              {page > 1 && <Link href={href} className={linkClass}>{t('firstPage')}</Link>}
            </div>
          )}
        </section>
      </div>
    </AdminShell>
  );
}

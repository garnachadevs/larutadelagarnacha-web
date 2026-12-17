import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { Search, ShoppingBag } from 'lucide-react';
import { requireAdminPanel } from '@/lib/admin-auth';
import {
  DELIVERY_METHODS,
  ORDER_MAX_PAGE,
  ORDER_PAGE_SIZE,
  ORDER_STATES,
  ORDER_TYPES,
  ORDER_UUID_PATTERN,
  orderListHref,
  parseOrderFilters,
  readOrderList,
  type OrderListResult,
  type OrderSearchParams,
} from '@/lib/admin-order-list';
import AdminShell from '../AdminShell';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<OrderSearchParams>;
}

const stateColors = {
  reservado: 'bg-amber-50 text-amber-900',
  cancelado: 'bg-red-50 text-red-800',
  expirado: 'bg-zinc-100 text-zinc-700',
  confirmado_prueba: 'bg-green-50 text-green-800',
} as const;

const inputClass = 'w-full min-w-0 rounded-xl border border-zinc-200 bg-white px-3 py-2.5 text-sm text-zinc-900 placeholder:text-zinc-500 focus:border-orange-500 focus:outline-none focus:ring-1 focus:ring-orange-500';
const labelClass = 'mb-1.5 block text-sm font-semibold text-zinc-900';
const linkClass = 'rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50 focus-visible:outline-2 focus-visible:outline-orange-500';

export default async function AdminOrdersPage({ params, searchParams }: Props) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const { valid, filters, idInput } = parseOrderFilters(await searchParams);
  const t = await getTranslations({ locale, namespace: 'AdminOrders' });
  const base = `/${locale}/admin/pedidos`;
  const { page } = filters;

  let result: OrderListResult | null = null;

  if (valid) {
    const { data, error } = await supabase.rpc('listar_pedidos_admin', {
      p_limite: ORDER_PAGE_SIZE,
      p_desplazamiento: (page - 1) * ORDER_PAGE_SIZE,
      p_estado: filters.estado,
      p_tipo: filters.tipo,
      p_metodo: filters.metodo,
      p_pedido_id: filters.pedidoId,
    });

    if (error?.code === '42501') notFound();
    if (!error) result = readOrderList(data, page);
  }

  const hasFilters = filters.estado !== null || filters.tipo !== null
    || filters.metodo !== null || filters.pedidoId !== null;
  const total = result?.total ?? 0;
  const allPages = Math.max(1, Math.ceil(total / ORDER_PAGE_SIZE));
  const pages = Math.min(allPages, ORDER_MAX_PAGE);
  const number = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX');
  const money = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    style: 'currency',
    currency: 'MXN',
    currencyDisplay: 'code',
  });
  const dates = new Intl.DateTimeFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    dateStyle: 'medium',
    timeStyle: 'short',
    timeZone: 'America/Mexico_City',
  });
  const formatMoney = (value: number | null) => value === null
    ? t('notRecorded')
    : money.format(value / 100);
  const formatDate = (value: string) => dates.format(new Date(value));

  return (
    <AdminShell locale={locale} active="orders">
      <div className="space-y-5">
        <header className="flex flex-wrap items-end justify-between gap-3">
          <div>
            <h1 className="text-3xl font-black text-zinc-900">{t('title')}</h1>
            <p className="mt-2 text-sm text-zinc-600">{t('subtitle')}</p>
          </div>
          {result !== null && (
            <p className="text-sm font-semibold tabular-nums text-zinc-600">
              {t('matches', { count: number.format(total) })}
            </p>
          )}
        </header>

        <form method="get" action={base} className="rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6">
          <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
            <div>
              <label htmlFor="pedido-estado" className={labelClass}>{t('state')}</label>
              <select id="pedido-estado" name="estado" defaultValue={filters.estado ?? ''} className={inputClass}>
                <option value="">{t('allStates')}</option>
                {ORDER_STATES.map(state => (
                  <option key={state} value={state}>{t(`state_${state}`)}</option>
                ))}
              </select>
            </div>
            <div>
              <label htmlFor="pedido-tipo" className={labelClass}>{t('type')}</label>
              <select id="pedido-tipo" name="tipo" defaultValue={filters.tipo ?? ''} className={inputClass}>
                <option value="">{t('allTypes')}</option>
                {ORDER_TYPES.map(type => (
                  <option key={type} value={type}>{t(`type_${type}`)}</option>
                ))}
              </select>
            </div>
            <div className="sm:col-span-2 xl:col-span-1">
              <label htmlFor="pedido-entrega" className={labelClass}>{t('delivery')}</label>
              <select id="pedido-entrega" name="entrega" defaultValue={filters.metodo ?? ''} className={inputClass}>
                <option value="">{t('allDelivery')}</option>
                {DELIVERY_METHODS.map(method => (
                  <option key={method} value={method}>{t(`delivery_${method}`)}</option>
                ))}
              </select>
            </div>
            <div className="sm:col-span-2">
              <label htmlFor="pedido-id" className={labelClass}>{t('orderId')}</label>
              <input
                id="pedido-id"
                name="id"
                type="text"
                defaultValue={idInput}
                maxLength={36}
                pattern={ORDER_UUID_PATTERN}
                title={t('idHelp')}
                placeholder={t('idPlaceholder')}
                autoComplete="off"
                spellCheck={false}
                className={inputClass}
              />
              <p className="mt-1.5 text-xs text-zinc-500">{t('idHelp')}</p>
            </div>
            <div className="flex flex-wrap items-end gap-2 sm:col-span-2 xl:col-span-1">
              <button type="submit" className="inline-flex items-center gap-2 rounded-xl bg-orange-600 px-4 py-2.5 text-sm font-bold text-white hover:bg-orange-700 focus-visible:outline-2 focus-visible:outline-orange-500">
                <Search aria-hidden="true" className="h-4 w-4" />
                {t('search')}
              </button>
              <Link href={base} className={linkClass}>{t('clear')}</Link>
            </div>
          </div>
        </form>

        {!valid ? (
          <p role="alert" className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950">{t('invalidFilters')}</p>
        ) : result === null ? (
          <div role="alert" className="space-y-3 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
            <p>{t('loadError')}</p>
            <form method="get" action={base}>
              <input type="hidden" name="estado" value={filters.estado ?? ''} />
              <input type="hidden" name="tipo" value={filters.tipo ?? ''} />
              <input type="hidden" name="entrega" value={filters.metodo ?? ''} />
              <input type="hidden" name="id" value={filters.pedidoId ?? ''} />
              <input type="hidden" name="page" value={page} />
              <button type="submit" className="font-bold underline">{t('retry')}</button>
            </form>
          </div>
        ) : (
          <>
            {result.pedidos.length > 0 ? (
              <>
                <p className="text-xs text-zinc-500">{t('dateZone')}</p>
                <div className="space-y-3">
                  {result.pedidos.map(order => (
                    <article key={order.id} className="overflow-hidden rounded-2xl border border-zinc-200 bg-white shadow-sm">
                      <div className="flex flex-wrap items-start justify-between gap-3 border-b border-zinc-100 p-4 sm:p-5">
                        <div className="min-w-0">
                          <h2 className="text-sm font-bold text-zinc-900">{t('order')}</h2>
                          <p className="mt-1 break-all font-mono text-xs font-semibold text-zinc-800 sm:text-sm">{order.id}</p>
                          <p className="mt-1 text-xs text-zinc-600">
                            {t('createdAt')}: <time dateTime={order.fecha_creacion}>{formatDate(order.fecha_creacion)}</time>
                          </p>
                        </div>
                        <div className="flex flex-wrap items-center justify-end gap-2">
                          <span className={`rounded-full px-3 py-1 text-xs font-bold ${stateColors[order.estado]}`}>
                            {t(`state_${order.estado}`)}
                          </span>
                          <Link
                            href={orderListHref(`${base}/${order.id}`, filters, page)}
                            prefetch={false}
                            aria-label={t('viewDetailAria', { id: order.id })}
                            className={linkClass}
                          >
                            {t('viewDetail')}
                          </Link>
                        </div>
                      </div>

                      <div className="grid gap-4 p-4 sm:grid-cols-2 sm:p-5 xl:grid-cols-3">
                        <div className="space-y-1">
                          <h3 className="text-xs font-semibold text-zinc-500">{t('type')}</h3>
                          <p className="font-bold text-zinc-900">{t(`type_${order.tipo}`)}</p>
                          <p className="text-xs text-zinc-600">{t('lines', { count: number.format(order.lineas) })}</p>
                          {order.unidades_producto > 0 && (
                            <p className="text-xs text-zinc-600">{t('productUnits', { count: number.format(order.unidades_producto) })}</p>
                          )}
                          {order.lugares_tour > 0 && (
                            <p className="text-xs text-zinc-600">{t('tourPlaces', { count: number.format(order.lugares_tour) })}</p>
                          )}
                        </div>
                        <div className="space-y-1">
                          <h3 className="text-xs font-semibold text-zinc-500">{t('delivery')}</h3>
                          <p className="font-bold text-zinc-900">{t(`delivery_${order.metodo_entrega}`)}</p>
                          <p className="text-xs text-zinc-600">
                            {t('expiresAt')}: <time dateTime={order.fecha_expiracion}>{formatDate(order.fecha_expiracion)}</time>
                          </p>
                          {order.fecha_cierre !== null && (
                            <p className="text-xs text-zinc-600">
                              {t('closedAt')}: <time dateTime={order.fecha_cierre}>{formatDate(order.fecha_cierre)}</time>
                            </p>
                          )}
                        </div>
                        <dl className="space-y-2 rounded-xl bg-zinc-50 p-3 text-sm sm:col-span-2 xl:col-span-1">
                          <div className="flex flex-wrap justify-between gap-1">
                            <dt className="text-zinc-600">{t('subtotal')}</dt>
                            <dd className="font-semibold tabular-nums text-zinc-900">{formatMoney(order.subtotal_centavos)}</dd>
                          </div>
                          <div className="flex flex-wrap justify-between gap-1">
                            <dt className="text-zinc-600">{t('shippingCost')}</dt>
                            <dd className="font-semibold tabular-nums text-zinc-900">{formatMoney(order.costo_envio_centavos)}</dd>
                          </div>
                          <div className="flex flex-wrap justify-between gap-1 border-t border-zinc-200 pt-2">
                            <dt className="font-bold text-zinc-900">{t('total')}</dt>
                            <dd className="font-black tabular-nums text-zinc-900">{formatMoney(order.total_centavos)}</dd>
                          </div>
                        </dl>
                      </div>
                      {order.reserva_vencida_sin_liberar && (
                        <p className="mx-4 mb-4 rounded-lg bg-amber-50 p-3 text-xs font-semibold text-amber-950 sm:mx-5 sm:mb-5">
                          {t('overdue')}
                        </p>
                      )}
                    </article>
                  ))}
                </div>
              </>
            ) : (
              <div className="rounded-2xl border border-zinc-200 bg-white p-8 text-center shadow-sm">
                <ShoppingBag className="mx-auto h-9 w-9 text-zinc-400" aria-hidden="true" />
                <p className="mt-3 text-sm text-zinc-700">
                  {t(total > 0 ? 'emptyPage' : hasFilters ? 'noMatches' : 'empty')}
                </p>
                {total > 0 && (
                  <Link href={orderListHref(base, filters, 1)} className="mt-4 inline-block font-bold text-orange-700">{t('firstPage')}</Link>
                )}
              </div>
            )}

            {total > 0 && result.pedidos.length > 0 && (
              <nav aria-label={t('pagination')} className="flex flex-wrap items-center justify-between gap-3">
                <p className="text-sm text-zinc-600">{t('pageInfo', { page: number.format(page), pages: number.format(pages) })}</p>
                <div className="flex flex-wrap gap-2">
                  {page > 1 && <Link href={orderListHref(base, filters, page - 1)} className={linkClass}>{t('previous')}</Link>}
                  {page < pages && <Link href={orderListHref(base, filters, page + 1)} className={linkClass}>{t('next')}</Link>}
                </div>
              </nav>
            )}
            {allPages > ORDER_MAX_PAGE && <p className="text-xs text-zinc-600">{t('limitNotice')}</p>}
          </>
        )}
      </div>
    </AdminShell>
  );
}

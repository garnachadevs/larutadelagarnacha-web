import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { ArrowLeft, Package, MapPin } from 'lucide-react';
import { requireAdminPanel } from '@/lib/admin-auth';
import { orderListHref, parseOrderFilters, type OrderSearchParams } from '@/lib/admin-order-list';
import { isOrderUuid, readOrderDetail } from '@/lib/admin-order-detail';
import AdminShell from '../../AdminShell';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string; orderId: string }>;
  searchParams: Promise<OrderSearchParams>;
}

const stateColors = {
  reservado: 'bg-amber-50 text-amber-900',
  cancelado: 'bg-red-50 text-red-800',
  expirado: 'bg-zinc-100 text-zinc-700',
  confirmado_prueba: 'bg-green-50 text-green-800',
} as const;

const cardClass = 'min-w-0 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6';
const labelClass = 'text-xs font-semibold text-zinc-600';
const valueClass = 'mt-1 break-words text-sm font-semibold text-zinc-900';

export default async function AdminOrderDetailPage({ params, searchParams }: Props) {
  const { locale: rawLocale, orderId: rawId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  if (!isOrderUuid(rawId)) notFound();
  const orderId = rawId.toLowerCase();
  const t = await getTranslations({ locale, namespace: 'AdminOrders' });
  const payments = await getTranslations({ locale, namespace: 'AdminPayments' });
  const shipping = await getTranslations({ locale, namespace: 'AdminShipping' });
  const base = `/${locale}/admin/pedidos`;
  const detailBase = `${base}/${orderId}`;
  const { valid, filters } = parseOrderFilters(await searchParams);
  const backHref = valid ? orderListHref(base, filters, filters.page) : base;
  const { data, error } = await supabase.rpc('obtener_pedido_admin', { p_pedido_id: orderId });

  if (error?.code === '42501' || (!error && data === null)) notFound();
  const detail = error ? null : readOrderDetail(data, orderId);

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
        <header className="space-y-2">
          <Link href={backHref} className="inline-flex items-center gap-2 rounded-lg py-2 text-sm font-bold text-zinc-700 hover:text-orange-700 focus-visible:outline-2 focus-visible:outline-orange-500">
            <ArrowLeft className="h-4 w-4" aria-hidden="true" />
            {t('backToOrders')}
          </Link>
          <h1 className="text-3xl font-black text-zinc-900">{t('detailTitle')}</h1>
          <p className="break-all font-mono text-sm font-semibold text-zinc-700">{orderId}</p>
        </header>

        {detail === null ? (
          <div role="alert" className="space-y-3 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
            <p>{t('detailError')}</p>
            <form method="get" action={detailBase}>
              {valid && (
                <>
                  <input type="hidden" name="estado" value={filters.estado ?? ''} />
                  <input type="hidden" name="tipo" value={filters.tipo ?? ''} />
                  <input type="hidden" name="entrega" value={filters.metodo ?? ''} />
                  <input type="hidden" name="id" value={filters.pedidoId ?? ''} />
                  <input type="hidden" name="page" value={filters.page} />
                </>
              )}
              <button type="submit" className="font-bold underline">{t('retry')}</button>
            </form>
          </div>
        ) : (
          <>
            <section className={cardClass}>
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div>
                  <p className="text-xs font-semibold text-zinc-600">{t('type')}</p>
                  <h2 className="mt-1 text-xl font-black text-zinc-900">{t(`type_${detail.pedido.tipo}`)}</h2>
                </div>
                <div className="flex flex-wrap items-center gap-2">
                <span className={`rounded-full px-3 py-1 text-xs font-bold ${stateColors[detail.pedido.estado]}`}>
                  {t(`state_${detail.pedido.estado}`)}
                </span>
                  <Link
                    href={`/${locale}/admin/pagos?id=${orderId}`}
                    prefetch={false}
                    className="rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50 focus-visible:outline-2 focus-visible:outline-orange-500"
                  >
                    {payments('viewPayments')}
                  </Link>
                  {detail.pedido.metodo_entrega === 'domicilio' && (
                    <Link href={`/${locale}/admin/envios/${orderId}`} prefetch={false}
                      className="rounded-xl bg-orange-700 px-4 py-2.5 text-sm font-bold text-white hover:bg-orange-800">
                      {shipping('title')}
                    </Link>
                  )}
                </div>
              </div>
              {detail.pedido.estado === 'confirmado_prueba' && (
                <p className="mt-3 rounded-lg bg-zinc-50 p-3 text-xs text-zinc-700">{t('testConfirmationNotice')}</p>
              )}
              {detail.pedido.reserva_vencida_sin_liberar && (
                <p className="mt-3 rounded-lg bg-amber-50 p-3 text-xs font-semibold text-amber-950">{t('overdue')}</p>
              )}

              <dl className="mt-4 grid gap-4 border-t border-zinc-100 pt-4 sm:grid-cols-2 xl:grid-cols-3">
                <div>
                  <dt className={labelClass}>{t('createdAt')}</dt>
                  <dd className={valueClass}><time dateTime={detail.pedido.fecha_creacion}>{formatDate(detail.pedido.fecha_creacion)}</time></dd>
                </div>
                <div>
                  <dt className={labelClass}>{t('expiresAt')}</dt>
                  <dd className={valueClass}><time dateTime={detail.pedido.fecha_expiracion}>{formatDate(detail.pedido.fecha_expiracion)}</time></dd>
                </div>
                <div>
                  <dt className={labelClass}>{t('closedAt')}</dt>
                  <dd className={valueClass}>
                    {detail.pedido.fecha_cierre === null
                      ? t('notRecorded')
                      : <time dateTime={detail.pedido.fecha_cierre}>{formatDate(detail.pedido.fecha_cierre)}</time>}
                  </dd>
                </div>
              </dl>
              <p className="mt-3 text-xs text-zinc-500">{t('dateZone')}</p>
            </section>

            <div className="grid items-start gap-5 xl:grid-cols-[minmax(0,1fr)_minmax(280px,0.65fr)]">
              <section className={cardClass}>
                <h2 className="text-lg font-black text-zinc-900">
                  {t('detailLines', { count: number.format(detail.partidas.length) })}
                </h2>
                {detail.partidas.length === 0 ? (
                  <p className="mt-4 rounded-xl bg-zinc-50 p-4 text-sm text-zinc-600">{t('noLines')}</p>
                ) : (
                  <div className="mt-4 space-y-3">
                    {detail.partidas.map(item => {
                      const name = locale === 'en' ? item.nombre_en || item.nombre_es : item.nombre_es;
                      const isProduct = item.tipo === 'producto';
                      const Icon = isProduct ? Package : MapPin;
                      return (
                        <article key={item.id} className="rounded-xl border border-zinc-200 bg-white p-4">
                          <div className="flex items-start gap-3">
                            <Icon aria-hidden="true" className="mt-0.5 h-5 w-5 shrink-0 text-orange-600" />
                            <div className="min-w-0">
                              <p className="text-xs font-semibold text-zinc-600">{t(`type_${item.tipo}`)}</p>
                              <h3 className="mt-1 break-words font-bold text-zinc-900">{name || t('notRecorded')}</h3>
                            </div>
                          </div>
                          {isProduct ? (
                            <dl className="mt-4 grid grid-cols-2 gap-3">
                              <div className="col-span-2 min-w-0">
                                <dt className={labelClass}>{t('lineSku')}</dt>
                                <dd className="mt-1 break-all text-sm text-zinc-900">{item.sku || t('notRecorded')}</dd>
                              </div>
                              <div>
                                <dt className={labelClass}>{t('lineSize')}</dt>
                                <dd className={valueClass}>{item.talla === 'unica' ? t('lineOneSize') : item.talla || t('notRecorded')}</dd>
                              </div>
                              <div>
                                <dt className={labelClass}>{t('lineColor')}</dt>
                                <dd className={valueClass}>{item.color === 'sin_color' ? t('lineNoColor') : item.color || t('notRecorded')}</dd>
                              </div>
                            </dl>
                          ) : (
                            <dl className="mt-4 grid gap-3 sm:grid-cols-2">
                              <div>
                                <dt className={labelClass}>{t('tourStarts')}</dt>
                                <dd className={valueClass}>{item.fecha_inicio_tour === null ? t('notRecorded') : formatDate(item.fecha_inicio_tour)}</dd>
                              </div>
                              <div>
                                <dt className={labelClass}>{t('tourEnds')}</dt>
                                <dd className={valueClass}>{item.fecha_fin_tour === null ? t('notRecorded') : formatDate(item.fecha_fin_tour)}</dd>
                              </div>
                            </dl>
                          )}
                          {item.recogida_en_esta_sesion && (
                            <p className="mt-3 rounded-lg bg-orange-50 p-3 text-xs font-semibold text-orange-900">{t('pickupHere')}</p>
                          )}
                          <dl className="mt-4 grid grid-cols-2 gap-3 rounded-lg bg-zinc-50 p-3 sm:grid-cols-3">
                            <div>
                              <dt className={labelClass}>{t(isProduct ? 'lineQuantity' : 'linePlaces')}</dt>
                              <dd className="mt-1 text-sm font-bold tabular-nums text-zinc-900">{number.format(item.cantidad)}</dd>
                            </div>
                            <div>
                              <dt className={labelClass}>{t('unitPrice')}</dt>
                              <dd className="mt-1 text-sm font-bold tabular-nums text-zinc-900">{formatMoney(item.precio_unitario_centavos)}</dd>
                            </div>
                            <div className="col-span-2 sm:col-span-1">
                              <dt className={labelClass}>{t('lineSubtotal')}</dt>
                              <dd className="mt-1 text-sm font-black tabular-nums text-zinc-900">{formatMoney(item.subtotal_centavos)}</dd>
                            </div>
                          </dl>
                        </article>
                      );
                    })}
                  </div>
                )}
              </section>

              <div className="min-w-0 space-y-5">
                <section className={cardClass}>
                  <h2 className="text-lg font-black text-zinc-900">{t('amountsTitle')}</h2>
                  <dl className="mt-4 space-y-3 text-sm">
                    <div className="flex flex-wrap justify-between gap-2">
                      <dt className="text-zinc-600">{t('subtotal')}</dt>
                      <dd className="font-semibold tabular-nums text-zinc-900">{formatMoney(detail.pedido.subtotal_centavos)}</dd>
                    </div>
                    <div className="flex flex-wrap justify-between gap-2">
                      <dt className="text-zinc-600">{t('shippingCost')}</dt>
                      <dd className="font-semibold tabular-nums text-zinc-900">{formatMoney(detail.pedido.costo_envio_centavos)}</dd>
                    </div>
                    <div className="flex flex-wrap justify-between gap-2 border-t border-zinc-200 pt-3">
                      <dt className="font-bold text-zinc-900">{t('total')}</dt>
                      <dd className="text-lg font-black tabular-nums text-zinc-900">{formatMoney(detail.pedido.total_centavos)}</dd>
                    </div>
                  </dl>

                  {detail.subtotal_coincide === false ? (
                    <div role="alert" className="mt-4 space-y-2 rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm text-amber-950">
                      <p className="font-bold">{t('subtotalMismatch')}</p>
                      <p>{t('sumOfLines')}: <strong>{formatMoney(detail.subtotal_partidas_centavos)}</strong></p>
                      <p>{t('subtotalMismatchHelp')}</p>
                    </div>
                  ) : detail.subtotal_coincide === null ? (
                    <p className="mt-4 rounded-lg bg-zinc-50 p-3 text-xs text-zinc-700">{t('subtotalUnavailable')}</p>
                  ) : null}
                </section>

                <section className={cardClass}>
                  <h2 className="text-lg font-black text-zinc-900">{t('deliveryDetail')}</h2>
                  <p className="mt-3 font-bold text-zinc-900">{t(`delivery_${detail.pedido.metodo_entrega}`)}</p>
                  {detail.entrega === null ? (
                    <p className="mt-2 text-sm text-zinc-600">{t('noDeliveryRecord')}</p>
                  ) : (
                    <>
                      <p className="mt-1 text-xs text-zinc-600">{t('deliveryRecordedAt')}: {formatDate(detail.entrega.fecha_creacion)}</p>
                      <dl className="mt-4 space-y-3 text-sm">
                        <div className="flex flex-wrap justify-between gap-2">
                          <dt className="text-zinc-600">{t('merchSubtotal')}</dt>
                          <dd className="font-semibold tabular-nums text-zinc-900">{formatMoney(detail.entrega.subtotal_mercancia_centavos)}</dd>
                        </div>
                        <div className="flex flex-wrap justify-between gap-2">
                          <dt className="text-zinc-600">{t('recordedDeliverySubtotal')}</dt>
                          <dd className="font-semibold tabular-nums text-zinc-900">{formatMoney(detail.entrega.subtotal_pedido_centavos)}</dd>
                        </div>
                        {detail.entrega.metodo === 'domicilio' && (
                          <>
                            <div className="flex flex-wrap justify-between gap-2">
                              <dt className="text-zinc-600">{t('recordedShippingRate')}</dt>
                              <dd className="font-semibold tabular-nums text-zinc-900">{formatMoney(detail.entrega.tarifa_aplicada_centavos)}</dd>
                            </div>
                            <div className="flex flex-wrap justify-between gap-2">
                              <dt className="text-zinc-600">{t('freeShippingThreshold')}</dt>
                              <dd className="font-semibold tabular-nums text-zinc-900">{formatMoney(detail.entrega.umbral_aplicado_centavos)}</dd>
                            </div>
                            <div className="flex flex-wrap justify-between gap-2">
                              <dt className="text-zinc-600">{t('freeShippingEnabled')}</dt>
                              <dd className="font-semibold text-zinc-900">{t(detail.entrega.envio_gratis_habilitado ? 'yes' : 'no')}</dd>
                            </div>
                          </>
                        )}
                      </dl>
                      {detail.entrega.subtotal_pedido_centavos !== detail.pedido.subtotal_centavos && (
                        <p role="alert" className="mt-3 rounded-lg bg-amber-50 p-3 text-xs font-semibold text-amber-950">
                          {t('deliverySubtotalMismatch')}
                        </p>
                      )}
                    </>
                  )}
                </section>
              </div>
            </div>
          </>
        )}
      </div>
    </AdminShell>
  );
}

import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { Search, Wallet } from 'lucide-react';
import { requireAdminPanel } from '@/lib/admin-auth';
import { ORDER_UUID_PATTERN } from '@/lib/admin-order-list';
import {
  APPLICATIONS, PREFERENCES, PROVIDER_STATE_PATTERN, KNOWN_PROVIDER_STATES,
  PAYMENT_MAX_PAGE, PAYMENT_PAGE_SIZE, parsePaymentFilters, paymentListHref,
  readPaymentList, type PaymentListResult, type PaymentSearchParams,
} from '@/lib/admin-payment-list';
import AdminShell from '../AdminShell';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<PaymentSearchParams>;
}

const inputClass = 'w-full min-w-0 rounded-xl border border-zinc-200 bg-white px-3 py-2.5 text-sm text-zinc-900 placeholder:text-zinc-500 focus:border-orange-500 focus:outline-none focus:ring-1 focus:ring-orange-500';
const labelClass = 'mb-1.5 block text-sm font-semibold text-zinc-900';
const linkClass = 'inline-flex items-center justify-center rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50 focus-visible:outline-2 focus-visible:outline-orange-500';
const badgeClass = 'rounded-full px-3 py-1 text-xs font-bold';
const dtClass = 'text-xs font-semibold text-zinc-600';
const ddClass = 'mt-1 break-words text-sm font-semibold text-zinc-900';

export default async function AdminPaymentsPage({ params, searchParams }: Props) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const t = await getTranslations({ locale, namespace: 'AdminPayments' });
  const orders = await getTranslations({ locale, namespace: 'AdminOrders' });
  const { valid, filters, idInput, providerInput } = parsePaymentFilters(await searchParams);
  const base = `/${locale}/admin/pagos`;
  const { page } = filters;
  let result: PaymentListResult | null = null;

  if (valid) {
    const { data, error } = await supabase.rpc('listar_pagos_admin', {
      p_limite: PAYMENT_PAGE_SIZE,
      p_desplazamiento: (page - 1) * PAYMENT_PAGE_SIZE,
      p_preferencia: filters.preference,
      p_aplicacion: filters.application,
      p_estado_proveedor: filters.provider,
      p_pedido_id: filters.orderId,
    });
    if (error?.code === '42501') notFound();
    if (!error) result = readPaymentList(data, filters);
  }

  const total = result?.total ?? 0;
  const allPages = Math.max(1, Math.ceil(total / PAYMENT_PAGE_SIZE));
  const pages = Math.min(allPages, PAYMENT_MAX_PAGE);
  const hasFilters = filters.preference !== null || filters.application !== null
    || filters.provider !== null || filters.orderId !== null;
  const formatLocale = locale === 'en' ? 'en-US' : 'es-MX';
  const number = new Intl.NumberFormat(formatLocale);
  const decimals = new Intl.NumberFormat(formatLocale, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const dates = new Intl.DateTimeFormat(formatLocale, {
    dateStyle: 'medium', timeStyle: 'short', timeZone: 'America/Mexico_City',
  });
  const money = (value: number, currency: string) => `${currency} ${decimals.format(value / 100)}`;
  const formatDate = (value: string | null) => value === null ? t('notRecorded') : dates.format(new Date(value));
  const providerLabel = (state: string) => KNOWN_PROVIDER_STATES.some(s => s === state)
    ? t(`provider_${state}`) : state;
  const match = (value: boolean | null) => (
    <span className={`${badgeClass} ${value === null ? 'bg-zinc-100 text-zinc-700' : value ? 'bg-green-50 text-green-800' : 'bg-red-50 text-red-800'}`}>
      {t(value === null ? 'unknown' : value ? 'matchesValue' : 'mismatch')}
    </span>
  );

  return (
    <AdminShell locale={locale} active="payments">
      <div className="space-y-5">
        <header className="flex flex-wrap items-end justify-between gap-3">
          <div>
            <h1 className="text-3xl font-black text-zinc-900">{t('title')}</h1>
            <p className="mt-2 text-sm text-zinc-600">{t('subtitle')}</p>
          </div>
          {result !== null && (
            <p className="text-sm font-semibold tabular-nums text-zinc-600">{t('records', { count: number.format(total) })}</p>
          )}
        </header>
        <div className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950">
          <p className="font-bold">{t('testNotice')}</p>
          <p className="mt-1">{t('countNotice')}</p>
        </div>

        <form method="get" action={base} className="rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6">
          <div className="grid gap-4 sm:grid-cols-2">
            <div>
              <label htmlFor="pago-preferencia" className={labelClass}>{t('preference')}</label>
              <select id="pago-preferencia" name="preferencia" defaultValue={filters.preference ?? ''} className={inputClass}>
                <option value="">{t('allPreferences')}</option>
                {PREFERENCES.map(value => <option key={value} value={value}>{t(`pref_${value}`)}</option>)}
              </select>
            </div>
            <div>
              <label htmlFor="pago-aplicacion" className={labelClass}>{t('application')}</label>
              <select id="pago-aplicacion" name="aplicacion" defaultValue={filters.application ?? ''} className={inputClass}>
                <option value="">{t('allApplications')}</option>
                {APPLICATIONS.map(value => <option key={value} value={value}>{t(`app_${value}`)}</option>)}
              </select>
            </div>
            <div>
              <label htmlFor="pago-proveedor" className={labelClass}>{t('providerState')}</label>
              <input id="pago-proveedor" name="proveedor" type="text" list="pago-estados" pattern={PROVIDER_STATE_PATTERN}
                defaultValue={providerInput} maxLength={60} placeholder="approved" autoComplete="off" spellCheck={false}
                className={inputClass} aria-describedby="pago-proveedor-ayuda" />
              <datalist id="pago-estados">
                {KNOWN_PROVIDER_STATES.map(state => <option key={state} value={state}>{providerLabel(state)}</option>)}
              </datalist>
              <p id="pago-proveedor-ayuda" className="mt-1.5 text-xs text-zinc-600">{t('providerHelp')}</p>
            </div>
            <div>
              <label htmlFor="pago-pedido" className={labelClass}>{t('orderId')}</label>
              <input id="pago-pedido" name="id" type="text" defaultValue={idInput} maxLength={36}
                pattern={ORDER_UUID_PATTERN} placeholder={t('orderPlaceholder')} autoComplete="off" spellCheck={false}
                className={inputClass} aria-describedby="pago-pedido-ayuda" />
              <p id="pago-pedido-ayuda" className="mt-1.5 text-xs text-zinc-600">{t('orderHelp')}</p>
            </div>
          </div>
          <div className="mt-4 flex flex-wrap gap-2">
            <button type="submit" className="inline-flex items-center gap-2 rounded-xl bg-orange-600 px-4 py-2.5 text-sm font-bold text-white hover:bg-orange-700 focus-visible:outline-2 focus-visible:outline-orange-500">
              <Search aria-hidden="true" className="h-4 w-4" />{t('search')}
            </button>
            <Link href={base} className={linkClass}>{t('clear')}</Link>
          </div>
        </form>

        {!valid ? (
          <p role="alert" className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950">{t('invalidFilters')}</p>
        ) : result === null ? (
          <div role="alert" className="space-y-3 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
            <p>{t('loadError')}</p>
            <form method="get" action={base}>
              <input type="hidden" name="preferencia" value={filters.preference ?? ''} />
              <input type="hidden" name="aplicacion" value={filters.application ?? ''} />
              <input type="hidden" name="proveedor" value={filters.provider ?? ''} />
              <input type="hidden" name="id" value={filters.orderId ?? ''} />
              <input type="hidden" name="page" value={page} />
              <button type="submit" className="font-bold underline">{t('retry')}</button>
            </form>
          </div>
        ) : (
          <>
            <p className="text-xs text-zinc-600">{t('dateZone')}</p>
            {result.registros.map(row => {
              const p = row.pago;
              const discrepancy = p !== null && (!p.monto_coincide || !p.moneda_coincide || !p.cuenta_coincide || p.referencia_coincide === false);
              const attention = p !== null && (discrepancy || p.live_mode_proveedor !== false || p.referencia_coincide === null
                || p.conflicto_version || p.evidencia_version === 'invalidada');
              return (
                <article key={p ? p.id : `intent:${row.intento_id}`} className="min-w-0 overflow-hidden rounded-2xl border border-zinc-200 bg-white shadow-sm">
                  <div className="flex flex-wrap items-start justify-between gap-3 border-b border-zinc-100 p-5">
                    <div className="min-w-0">
                      <p className="text-xs font-bold text-zinc-600">{p ? t('observation') : t('intent')}</p>
                      <p className="mt-1 break-all font-mono text-sm font-semibold text-zinc-900">{p?.id ?? row.intento_id}</p>
                      {p && <p className="mt-1 break-all text-xs text-zinc-600">{t('intentId')}: {row.intento_id}</p>}
                    </div>
                    <div className="flex flex-wrap items-center gap-2">
                      <span className={`${badgeClass} bg-zinc-100 text-zinc-700`}>{t('testMode')}</span>
                      <span className={`${badgeClass} ${p?.estado_aplicacion === 'aplicado_prueba' ? 'bg-green-50 text-green-800' : 'bg-amber-50 text-amber-950'}`}>
                        {t(`app_${p?.estado_aplicacion ?? 'sin_observaciones'}`)}
                      </span>
                    </div>
                  </div>
                  <div className="space-y-4 p-5">
                    <div className="flex flex-wrap items-start justify-between gap-3 rounded-xl bg-zinc-50 p-3">
                      <div className="min-w-0">
                        <p className={dtClass}>{t('order')}</p>
                        <p className="mt-1 break-all font-mono text-sm font-semibold text-zinc-900">{row.pedido_id}</p>
                        <p className="mt-1 text-xs text-zinc-600">{orders(`state_${row.estado_pedido}`)}</p>
                      </div>
                      <Link href={`/${locale}/admin/pedidos/${row.pedido_id}`} prefetch={false} className={linkClass}>{t('viewOrder')}</Link>
                    </div>
                    <dl className="grid gap-4 sm:grid-cols-2">
                      <div><dt className={dtClass}>{t('preference')}</dt><dd className={ddClass}>{t(`pref_${row.estado_preferencia}`)}</dd></div>
                      <div><dt className={dtClass}>{t('providerState')}</dt><dd className={ddClass}>{p ? providerLabel(p.estado_proveedor) : t('notRecorded')}</dd></div>
                      <div><dt className={dtClass}>{t('expectedAmount')}</dt><dd className="mt-1 break-words text-lg font-black tabular-nums text-zinc-900">{money(row.monto_esperado_centavos, row.moneda_esperada)}</dd></div>
                      <div><dt className={dtClass}>{t('observedAmount')}</dt><dd className="mt-1 break-words text-lg font-black tabular-nums text-zinc-900">{p ? money(p.monto_observado_centavos, p.moneda_observada) : t('notRecorded')}</dd></div>
                    </dl>
                    <p className="text-xs text-zinc-600">{t('intentCreated')}: {formatDate(row.fecha_creacion_intento)} · {t('intentUpdated')}: {formatDate(row.fecha_actualizacion_intento)}</p>
                    {p === null ? (
                      <p className="rounded-lg bg-zinc-50 p-3 text-sm text-zinc-700">{t('noObservation')}</p>
                    ) : (
                      <>
                        {attention && <p className="rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm font-semibold text-amber-950">{t('attention')}</p>}
                        {p.estado_proveedor === 'approved' && p.estado_aplicacion === 'sin_aplicar' && <p className="rounded-lg bg-zinc-50 p-3 text-sm text-zinc-800">{t('approvedNotApplied')}</p>}
                        <section className="rounded-xl border border-zinc-200 p-4">
                          <h2 className="font-bold text-zinc-900">{t('checks')}</h2>
                          <dl className="mt-3 grid gap-3 sm:grid-cols-2">
                            {([
                              ['checkAmount', p.monto_coincide], ['checkCurrency', p.moneda_coincide],
                              ['checkAccount', p.cuenta_coincide], ['checkReference', p.referencia_coincide],
                            ] as const).map(([key, value]) => (
                              <div key={key} className="flex flex-wrap items-center justify-between gap-2">
                                <dt className="text-sm text-zinc-700">{t(key)}</dt><dd>{match(value)}</dd>
                              </div>
                            ))}
                          </dl>
                        </section>
                        <dl className="grid gap-3 rounded-xl bg-zinc-50 p-4 sm:grid-cols-2">
                          <div><dt className={dtClass}>{t('providerMode')}</dt><dd className={`${ddClass} ${p.live_mode_proveedor !== false ? 'text-amber-900' : ''}`}>{t(p.live_mode_proveedor === null ? 'unknown' : p.live_mode_proveedor ? 'liveReported' : 'testReported')}</dd></div>
                          <div><dt className={dtClass}>{t('evidence')}</dt><dd className={ddClass}>{t(`evidence_${p.evidencia_version}`)}</dd></div>
                          <div><dt className={dtClass}>{t('currentConflict')}</dt><dd className={ddClass}>{t(p.conflicto_version ? 'yes' : 'no')}</dd></div>
                          <div><dt className={dtClass}>{t('previousEvidence')}</dt><dd className={ddClass}>{t(p.evidencia_anterior ? 'yes' : 'no')}</dd></div>
                          <div><dt className={dtClass}>{t('previousConflict')}</dt><dd className={ddClass}>{t(p.conflicto_anterior ? 'yes' : 'no')}</dd></div>
                        </dl>
                        <dl className="grid gap-3 text-xs sm:grid-cols-2">
                          <div><dt className={dtClass}>{t('firstObserved')}</dt><dd className={ddClass}>{formatDate(p.fecha_primera_observacion)}</dd></div>
                          <div><dt className={dtClass}>{t('lastObserved')}</dt><dd className={ddClass}>{formatDate(p.fecha_ultima_observacion)}</dd></div>
                          <div><dt className={dtClass}>{t('providerUpdated')}</dt><dd className={ddClass}>{formatDate(p.fecha_actualizacion_proveedor)}</dd></div>
                          <div><dt className={dtClass}>{t('providerApproved')}</dt><dd className={ddClass}>{formatDate(p.fecha_aprobacion_proveedor)}</dd></div>
                        </dl>
                      </>
                    )}
                  </div>
                </article>
              );
            })}
            {result.registros.length === 0 && (
              <div className="rounded-2xl border border-dashed border-zinc-300 bg-white p-8 text-center">
                <Wallet className="mx-auto h-8 w-8 text-zinc-400" aria-hidden="true" />
                <p className="mt-3 text-sm text-zinc-700">{t(total > 0 ? 'emptyPage' : hasFilters ? 'noMatches' : 'empty')}</p>
                {total > 0 && <Link href={paymentListHref(base, filters, 1)} className="mt-4 inline-block font-bold text-orange-700">{t('firstPage')}</Link>}
              </div>
            )}
            {total > 0 && result.registros.length > 0 && (
              <nav aria-label={t('pagination')} className="flex flex-wrap items-center justify-between gap-3">
                <p className="text-sm text-zinc-600">{t('pageInfo', { page: number.format(page), pages: number.format(pages) })}</p>
                <div className="flex flex-wrap gap-2">
                  {page > 1 && <Link href={paymentListHref(base, filters, page - 1)} className={linkClass}>{t('previous')}</Link>}
                  {page < pages && <Link href={paymentListHref(base, filters, page + 1)} className={linkClass}>{t('next')}</Link>}
                </div>
              </nav>
            )}
            {allPages > PAYMENT_MAX_PAGE && <p className="text-xs text-zinc-600">{t('limitNotice')}</p>}
          </>
        )}
      </div>
    </AdminShell>
  );
}

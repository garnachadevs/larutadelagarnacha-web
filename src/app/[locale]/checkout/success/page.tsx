import { getTranslations } from 'next-intl/server';
import Link from 'next/link';
import { inspectDemoPayment, demoError } from '@/lib/mercadopago-demo';
import { formatTourPrice } from '@/lib/tour-display';
export const dynamic = 'force-dynamic';

export default async function CheckoutSuccessPage({ params, searchParams }: { params: Promise<{ locale: string }>; searchParams: Promise<{ order?: string | string[] }> }) {
  const { locale } = await params;
  const en = locale === 'en';
  const lang = en ? 'en' : 'es';
  const t = await getTranslations({ locale: lang, namespace: 'PaymentResult' });
  const shipping = await getTranslations({ locale: lang, namespace: 'Shipping' });
  const { order } = await searchParams;
  let result: Awaited<ReturnType<typeof inspectDemoPayment>> | null = null;
  let error = '';
  try { result = await inspectDemoPayment(order); } catch (err) { error = demoError(err); }
  const labels: Record<string, string> = {
    approved: t('status_approved'),
    pending: t('status_pending'),
    in_process: t('status_in_process'),
    rejected: t('status_rejected'),
    not_found: t('status_not_found'),
    cancelled: t('status_cancelled'),
    refunded: t('status_refunded'),
  };
  const reservationLabels: Record<string, string> = {
    reservado: t('reservation_reserved'),
    cancelado: t('reservation_cancelled'),
    expirado: t('reservation_expired'),
  };
  return <section className="mx-auto max-w-2xl px-4 pt-32 pb-20 text-zinc-900">
    <p className="text-sm font-bold text-sky-700">MERCADO PAGO · {t('mode')}</p>
    <div className="mt-4 space-y-4 rounded-3xl border border-zinc-200 p-6 shadow-sm">
      <h1 className="text-2xl font-black">{result ? (labels[result.status] ?? (t('statusReturned'))) : (t('verificationFailed'))}</h1>
      {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-red-700">{error === 'PEDIDO_LEGADO' ? shipping('legacyOrder') : error}</p>}
      {result && <><p className="text-sm">{t('source')}</p><p className="font-bold">{formatTourPrice(result.cents, lang)}</p><p className="break-all text-xs">{t('order')}: {result.orderId}</p><p className="text-sm">{t('payment')}: {result.paymentId || '—'} · {result.status}</p><p className="text-sm">{t('reservationStatus')}: {reservationLabels[result.orderState] ?? t('reservation_unknown')}</p>{result.multiple && <p className="text-red-700">{t('multiple')}</p>}</>}
      <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t('demoNotice')}</p>
      {typeof order === 'string' && <a href={`/${lang}/checkout/success?order=${encodeURIComponent(order)}`} className="block rounded-xl bg-sky-600 p-3 text-center font-bold text-white">{t('checkAgain')}</a>}
      <Link href={`/${lang}/checkout`} className="block text-center font-bold text-orange-700">{t('returnCheckout')}</Link>
    </div>
  </section>;
}

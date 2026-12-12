'use client';
import { useTranslations } from 'next-intl';
import { useState, useTransition } from 'react';
import Link from 'next/link';
import { verifyDemoPayment } from '@/app/actions/mercadopago-demo';
import { formatTourPrice } from '@/lib/tour-display';

type Verification = Awaited<ReturnType<typeof verifyDemoPayment>>;
export default function PaymentVerification({ locale, orderId }: { locale: 'es' | 'en'; orderId: string }) {
  const t = useTranslations('PaymentResult');
  const shipping = useTranslations('Shipping');
  const [response, setResponse] = useState<Verification | null>(null);
  const [pending, startTransition] = useTransition();
  const result = response?.ok ? response.result : null;
  const error = response && !response.ok ? response.code : '';
  function verify() {
    setResponse(null);
    startTransition(async () => {
      try { setResponse(await verifyDemoPayment(orderId)); }
      catch { setResponse({ ok: false, code: 'UNAVAILABLE' }); }
    });
  }
  const labels: Record<string, string> = {
    approved: t('status_approved'), pending: t('status_pending'), in_process: t('status_in_process'),
    rejected: t('status_rejected'), not_found: t('status_not_found'), cancelled: t('status_cancelled'), refunded: t('status_refunded'),
  };
  const reservationLabels: Record<string, string> = {
    reservado: t('reservation_reserved'), cancelado: t('reservation_cancelled'), expirado: t('reservation_expired'), confirmado_prueba: t('reservation_confirmed_test'),
  };
  return <section className="mx-auto max-w-2xl px-4 pt-32 pb-20 text-zinc-900">
    <p className="text-sm font-bold text-sky-700">MERCADO PAGO · {t('mode')}</p>
    <div className="mt-4 space-y-4 rounded-3xl border border-zinc-200 p-6 shadow-sm">
      <h1 className="text-2xl font-black">{result ? (labels[result.status] ?? t('statusReturned')) : error ? t('verificationFailed') : t('verifyHeading')}</h1>
      {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-red-700">{error === 'PEDIDO_LEGADO' ? shipping('legacyOrder') : error === 'PAYMENT_DISCREPANCY' ? t('discrepancy') : error === 'PAYMENT_LIMIT' ? t('limit') : `${t('verificationFailed')} (${error})`}</p>}
      {result && <><p className="text-sm">{t('source')}</p><p className="font-bold">{formatTourPrice(result.cents, locale)}</p><p className="break-all text-xs">{t('order')}: {result.orderId}</p><p className="text-sm">{t('payment')}: {result.paymentId || '—'} · {result.status}</p><p className="text-sm">{t('reservationStatus')}: {reservationLabels[result.orderState] ?? t('reservation_unknown')}</p><p className="text-sm">{t('recorded', { count: result.recorded })}</p>{result.orderState === 'confirmado_prueba' && <p className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-900">{t('confirmedTestNotice')}</p>}{result.multiple && <p className="text-red-700">{t('multiple')}</p>}</>}
      <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t('demoNotice')}</p>
      {orderId && <button type="button" onClick={verify} disabled={pending} className="block w-full rounded-xl bg-sky-600 p-3 text-center font-bold text-white disabled:opacity-50">{pending ? t('checking') : response ? t('checkAgain') : t('verifyHeading')}</button>}
      <Link href={`/${locale}/checkout`} className="block text-center font-bold text-orange-700">{t('returnCheckout')}</Link>
    </div>
  </section>;
}

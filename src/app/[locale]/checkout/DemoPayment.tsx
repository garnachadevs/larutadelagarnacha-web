'use client';
import { useTranslations } from 'next-intl';
import { useState, useTransition } from 'react';
import Link from 'next/link';
import { startDemoPayment } from '@/app/actions/mercadopago-demo';

export default function DemoPayment({ orderId, locale, enabled }: { orderId: string; locale: string; enabled: boolean }) {
  const t = useTranslations('Payment');
  const [url, setUrl] = useState('');
  const [error, setError] = useState('');
  const [pending, startTransition] = useTransition();
  if (!enabled) return null;
  const errorLabels: Record<string, string> = {
    PREFERENCIA_EN_PROCESO: t('preferenceProcessing'),
    PREFERENCIA_INCIERTA: t('preferenceUncertain'),
    PREFERENCIA_FALLIDA: t('preferenceFailed'),
    PAYMENT_ALREADY_OBSERVED: t('paymentObserved'),
  };
  function start() {
    setError('');
    startTransition(async () => {
      try {
        const result = await startDemoPayment(orderId);
        if (result.ok) setUrl(result.url);
        else setError(result.code);
      } catch { setError('UNAVAILABLE'); }
    });
  }
  return <div className="space-y-3 rounded-2xl border border-sky-200 bg-sky-50 p-4 text-sky-950">
    <h3 className="text-lg font-black">{t('heading')}</h3>
    <p className="text-sm">{t('instructions')}</p>
    {!url ? <button type="button" onClick={start} disabled={pending} className="w-full rounded-xl bg-sky-600 p-3 font-bold text-white disabled:opacity-50">{pending ? (t('preparing')) : (t('prepare'))}</button> : <a href={url} target="_blank" rel="noopener noreferrer" className="block rounded-xl bg-sky-600 p-3 text-center font-bold text-white">{t('open')} ↗</a>}
    {error && <p role="alert" className="rounded-lg bg-white p-2 text-sm text-red-700">{errorLabels[error] ?? `${t('error')} (${error})`}</p>}
    <Link prefetch={false} href={`/${locale}/checkout/success?order=${encodeURIComponent(orderId)}`} className="block rounded-xl border border-sky-300 bg-white p-3 text-center font-bold">{t('verify')}</Link>
    <p className="text-xs">{t('returnNotice')}</p>
  </div>;
}

'use client';
import { useState, useTransition } from 'react';
import Link from 'next/link';
import { startDemoPayment } from '@/app/actions/mercadopago-demo';

export default function DemoPayment({ orderId, locale, enabled }: { orderId: string; locale: string; enabled: boolean }) {
  const en = locale === 'en';
  const [url, setUrl] = useState('');
  const [error, setError] = useState('');
  const [pending, startTransition] = useTransition();
  if (!enabled) return null;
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
    <h3 className="text-lg font-black">Mercado Pago · {en ? 'Test checkout' : 'Pago de prueba'}</h3>
    <p className="text-sm">{en ? 'Use a separate test buyer and test card only. No real money or valid tickets.' : 'Usa una cuenta compradora y tarjeta de prueba. Sin dinero real ni boletos válidos.'}</p>
    {!url ? <button type="button" onClick={start} disabled={pending} className="w-full rounded-xl bg-sky-600 p-3 font-bold text-white disabled:opacity-50">{pending ? (en ? 'Preparing…' : 'Preparando…') : (en ? 'Prepare test payment' : 'Preparar pago de prueba')}</button> : <a href={url} target="_blank" rel="noopener noreferrer" className="block rounded-xl bg-sky-600 p-3 text-center font-bold text-white">{en ? 'Open Mercado Pago in new tab' : 'Abrir Mercado Pago en otra pestaña'} ↗</a>}
    {error && <p role="alert" className="rounded-lg bg-white p-2 text-sm text-red-700">{en ? 'Could not prepare test payment' : 'No se pudo preparar el pago de prueba'}: {error}</p>}
    <Link href={`/${locale}/checkout/success?order=${encodeURIComponent(orderId)}`} className="block rounded-xl border border-sky-300 bg-white p-3 text-center font-bold">{en ? 'Verify payment with Mercado Pago' : 'Verificar resultado en Mercado Pago'}</Link>
    <p className="text-xs">{en ? 'Return to this tab after paying. Verify before cancelling or starting another payment. This demo does not settle inventory.' : 'Regresa a esta pestaña al terminar. Verifica antes de cancelar o iniciar otro pago. Esta demo no descuenta inventario definitivo.'}</p>
  </div>;
}

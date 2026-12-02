import Link from 'next/link';
import { inspectDemoPayment, demoError } from '@/lib/mercadopago-demo';
import { formatTourPrice } from '@/lib/tour-display';
export const dynamic = 'force-dynamic';

export default async function CheckoutSuccessPage({ params, searchParams }: { params: Promise<{ locale: string }>; searchParams: Promise<{ order?: string | string[] }> }) {
  const { locale } = await params;
  const en = locale === 'en';
  const lang = en ? 'en' : 'es';
  const { order } = await searchParams;
  let result: Awaited<ReturnType<typeof inspectDemoPayment>> | null = null;
  let error = '';
  try { result = await inspectDemoPayment(order); } catch (err) { error = demoError(err); }
  const labels: Record<string, [string, string]> = {
    approved: ['Pago de prueba aprobado por Mercado Pago', 'Test payment approved by Mercado Pago'],
    pending: ['Pago de prueba pendiente', 'Test payment pending'],
    in_process: ['Pago de prueba en revisión', 'Test payment under review'],
    rejected: ['Pago de prueba rechazado', 'Test payment rejected'],
    not_found: ['Todavía no encontramos un pago coincidente', 'No matching payment found yet'],
    cancelled: ['Pago cancelado', 'Payment cancelled'],
    refunded: ['Pago reembolsado', 'Payment refunded'],
  };
  return <section className="mx-auto max-w-2xl px-4 pt-32 pb-20 text-zinc-900">
    <p className="text-sm font-bold text-sky-700">MERCADO PAGO · {en ? 'TEST MODE' : 'MODO DE PRUEBA'}</p>
    <div className="mt-4 space-y-4 rounded-3xl border border-zinc-200 p-6 shadow-sm">
      <h1 className="text-2xl font-black">{result ? (labels[result.status]?.[en ? 1 : 0] ?? (en ? 'Payment status returned' : 'Estado del pago consultado')) : (en ? 'Payment could not be verified' : 'No se pudo verificar el pago')}</h1>
      {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-red-700">{error}</p>}
      {result && <><p className="text-sm">{en ? 'Status obtained from the server API, not from the return URL.' : 'Estado obtenido desde la API en el servidor, no desde la URL de retorno.'}</p><p className="font-bold">{formatTourPrice(result.cents, lang)}</p><p className="break-all text-xs">{en ? 'Order' : 'Pedido'}: {result.orderId}</p><p className="text-sm">{en ? 'Payment' : 'Pago'}: {result.paymentId || '—'} · {result.status}</p><p className="text-sm">{en ? 'Reservation status' : 'Estado de la reserva'}: {result.orderState}</p>{result.multiple && <p className="text-red-700">{en ? 'Multiple approved test payments found. Do not retry.' : 'Hay varios pagos de prueba aprobados. No repitas el pago.'}</p>}</>}
      <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{en ? 'Demo only. No sale is finalized, no real shipment or valid ticket is issued. Reservations still expire normally.' : 'Solo demostración. No se finaliza una venta, no se realiza envío ni se emite boleto válido. Las reservas siguen venciendo normalmente.'}</p>
      {typeof order === 'string' && <a href={`/${lang}/checkout/success?order=${encodeURIComponent(order)}`} className="block rounded-xl bg-sky-600 p-3 text-center font-bold text-white">{en ? 'Check again' : 'Consultar nuevamente'}</a>}
      <Link href={`/${lang}/checkout`} className="block text-center font-bold text-orange-700">{en ? 'Return to checkout' : 'Volver al checkout'}</Link>
    </div>
  </section>;
}

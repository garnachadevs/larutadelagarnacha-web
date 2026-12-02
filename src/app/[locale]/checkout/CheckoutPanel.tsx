'use client';

import { useEffect, useRef, useState, useTransition } from 'react';
import Link from 'next/link';
import DemoPayment from './DemoPayment';
import { useRouter } from 'next/navigation';
import { useCartStore } from '@/store/useCartStore';
import { reserveOrder, cancelOrder } from '@/app/actions/orders';
import { formatTourDate, formatTourPrice } from '@/lib/tour-display';
import type { ReservedOrder, OrderItemInput } from '@/types/order.types';

function Clock({ expires, serverNow, isEn }: { expires: string; serverNow: number; isEn: boolean }) {
  const initial = Math.max(0, Math.ceil((Date.parse(expires) - serverNow) / 1000));
  const [remaining, setRemaining] = useState(initial);
  useEffect(() => {
    const start = performance.now();
    const timer = window.setInterval(() => {
      setRemaining(Math.max(0, Math.ceil(initial - (performance.now() - start) / 1000)));
    }, 250);
    return () => window.clearInterval(timer);
  }, [initial]);
  return <div className="rounded-xl bg-orange-50 p-4 text-center text-orange-900">
    <p className="text-sm">{remaining > 0 ? (isEn ? 'Estimated time remaining' : 'Tiempo restante estimado') : (isEn ? 'Reservation expired. Refresh to check its release.' : 'Reserva vencida. Actualiza para comprobar su liberación.')}</p>
    <p className="text-3xl font-black tabular-nums">{Math.floor(remaining / 60)}:{String(remaining % 60).padStart(2, '0')}</p>
  </div>;
}

export default function CheckoutPanel({ locale, authenticated, order, loadError, serverNow, enabled }: {
  locale: string; authenticated: boolean; order: ReservedOrder | null; loadError: boolean; serverNow: number; enabled: boolean;
}) {
  const isEn = locale === 'en';
  const router = useRouter();
  const items = useCartStore(s => s.items);
  const openCart = useCartStore(s => s.openCart);
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState('');
  const attempt = useRef<{ signature: string; key: string } | null>(null);
  const money = (cents: number) => formatTourPrice(cents, locale);
  const message = (code: string) => {
    switch (code) {
      case 'AUTH_REQUIRED': return isEn ? 'Sign in again.' : 'Inicia sesión nuevamente.';
      case 'RESERVA_ACTIVA_EXISTENTE': return isEn ? 'You already have an active reservation. Refresh or cancel it.' : 'Ya tienes una reserva activa. Actualiza o cancélala.';
      case 'LUGARES_INSUFICIENTES': case 'TOUR_NO_DISPONIBLE': case 'TOUR_FUERA_DE_VENTA':
        return isEn ? 'Tour availability changed. Check the dates and quantities.' : 'Cambió la disponibilidad del tour. Revisa las fechas y cantidades.';
      case 'INVENTARIO_INSUFICIENTE': case 'PRODUCTO_NO_DISPONIBLE':
        return isEn ? 'Product availability changed. Review your cart.' : 'Cambió la disponibilidad del producto. Revisa el carrito.';
      case 'CARRITO_INVALIDO': case 'CLAVE_REUTILIZADA':
        return isEn ? 'Review your cart and try again.' : 'Revisa tu carrito e inténtalo nuevamente.';
      default: return isEn ? 'The operation could not be completed. Refresh before retrying.' : 'No se pudo completar la operación. Actualiza antes de reintentar.';
    }
  };
  function reserve() {
    const payload: OrderItemInput[] = items.map(i => ({ tipo: i.type === 'product' ? 'producto' : 'tour', id: i.id, cantidad: i.quantity }));
    const signature = JSON.stringify(payload);
    if (!attempt.current || attempt.current.signature !== signature) attempt.current = { signature, key: crypto.randomUUID() };
    const key = attempt.current.key;
    setError('');
    startTransition(async () => {
      try {
        const result = await reserveOrder(key, payload);
        if (!result.ok) setError(message(result.code));
        if (result.ok || (!result.ok && result.code === 'RESERVA_VENCIDA')) attempt.current = null;
        // Incluso si falla la respuesta, buscar un pedido existente antes de repetir.
        router.refresh();
      } catch { setError(message('UNAVAILABLE')); router.refresh(); }
    });
  }
  function cancel() {
    if (!order) return;
    const id = order.id;
    setError('');
    startTransition(async () => {
      try {
        const result = await cancelOrder(id);
        if (!result.ok) setError(message(result.code));
        else attempt.current = null;
        router.refresh();
      } catch { setError(message('UNAVAILABLE')); router.refresh(); }
    });
  }
  const subtotal = items.reduce((sum, i) => sum + Math.round(i.price * 100) * i.quantity, 0);
  return <section className="mx-auto max-w-3xl px-4 pt-32 pb-20 text-zinc-900 sm:px-6">
    <h1 className="text-3xl font-black sm:text-4xl">{isEn ? 'Review your reservation' : 'Revisa tu reservación'}</h1>
    <p className="mt-5 rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">{isEn ? 'Development only. Test payments only; no real charges, valid tickets or final shipping quotes.' : 'Modo de desarrollo. Solo pagos de prueba, sin cargos reales, boletos válidos ni cotización definitiva de envío.'}</p>
    {error && <p role="alert" className="mt-4 rounded-xl bg-red-50 p-4 text-sm text-red-700">{error}</p>}
    {loadError ? <p role="alert" className="mt-6 text-red-700">{isEn ? 'Orders could not be loaded. Refresh before continuing.' : 'No se pudieron consultar tus pedidos. Actualiza antes de continuar.'}</p> : order ? (
      <div className="mt-6 space-y-4 rounded-3xl border border-zinc-200 p-6 shadow-sm">
        <h2 className="text-xl font-black">{isEn ? 'Reservation recorded — not paid' : 'Reserva registrada — sin pago'}</h2>
        <p className="break-all text-xs text-zinc-500">{order.id}</p>
        <Clock key={`${order.id}:${serverNow}`} expires={order.fecha_expiracion} serverNow={serverNow} isEn={isEn} />
        <p className="text-xs text-zinc-500">{isEn ? 'Expires' : 'Vence'}: {formatTourDate(order.fecha_expiracion, locale)}</p>
        {order.items.map(i => <div key={i.id} className="flex justify-between gap-3 border-b border-zinc-100 py-3">
          <div><p className="font-semibold">{(isEn ? i.nombre_en : i.nombre_es) || i.nombre_es}</p>
            <p className="text-xs text-zinc-500">{i.cantidad} × {money(i.precio_unitario_centavos)} {i.talla ? `· ${i.talla}` : ''}</p>
            {i.fecha_inicio_tour && <p className="text-xs text-zinc-500">{formatTourDate(i.fecha_inicio_tour, locale)}</p>}
          </div><span className="font-bold">{money(i.subtotal_centavos)}</span>
        </div>)}
        <div className="flex justify-between gap-3 text-lg font-black"><span>{isEn ? 'Reserved subtotal' : 'Subtotal reservado'}</span><span>{money(order.subtotal_centavos)}</span></div>
        <p className="text-xs text-zinc-500">{isEn ? 'Your cart can be edited separately. Changes do not alter this reservation.' : 'Puedes editar tu carrito por separado. Los cambios no modifican esta reserva.'}</p>
        <DemoPayment key={order.id} orderId={order.id} locale={locale} enabled={enabled} />
        <button type="button" disabled={pending || !enabled} onClick={cancel} className="w-full rounded-xl border border-red-200 p-3 font-bold text-red-700 disabled:opacity-50">{isEn ? 'Cancel reservation' : 'Cancelar reserva'}</button>
      </div>
    ) : (
      <div className="mt-6 space-y-4 rounded-3xl border border-zinc-200 p-6 shadow-sm">
        <h2 className="text-xl font-black">{isEn ? 'Your cart' : 'Tu carrito'}</h2>
        {!items.length && <p className="text-zinc-500">{isEn ? 'Your cart is empty.' : 'Tu carrito está vacío.'}</p>}
        {items.map(i => <div key={`${i.type}:${i.id}:${i.selectedSize ?? ''}`} className="flex justify-between gap-3 border-b border-zinc-100 py-3"><div><p className="font-semibold">{i.title}</p><p className="text-xs text-zinc-500">{i.quantity} × {money(Math.round(i.price * 100))} {i.selectedSize ? `· ${i.selectedSize}` : ''}</p>{i.tourDate && <p className="text-xs text-zinc-500">{i.tourDate}</p>}</div><span className="font-bold">{money(Math.round(i.price * 100) * i.quantity)}</span></div>)}
        <div className="flex justify-between gap-3 font-bold"><span>{isEn ? 'Estimated subtotal' : 'Subtotal estimado'}</span><span>{money(subtotal)}</span></div>
        <p className="text-sm text-zinc-500">{isEn ? 'Prices and availability are checked on confirmation. No stock is held yet.' : 'Los precios y la disponibilidad se comprobarán al confirmar. Aún no hay existencias apartadas.'}</p>
        <button type="button" onClick={openCart} className="w-full rounded-xl border border-zinc-300 p-3 font-bold">{isEn ? 'Edit cart' : 'Editar carrito'}</button>
        {!authenticated ? <Link href={`/${locale}/login`} className="block rounded-xl bg-orange-500 p-3 text-center font-bold text-white">{isEn ? 'Sign in to reserve' : 'Inicia sesión para reservar'}</Link> : <button type="button" disabled={pending || !items.length || !enabled} onClick={reserve} className="w-full rounded-xl bg-orange-500 p-3 font-bold text-white disabled:opacity-50">{pending ? (isEn ? 'Processing…' : 'Procesando…') : (isEn ? 'Confirm test reservation' : 'Confirmar reserva de prueba')}</button>}
      </div>
    )}
    <div className="mt-6 flex flex-wrap gap-4 text-sm font-semibold text-orange-700">
      <button type="button" onClick={() => { setError(''); router.refresh(); }} disabled={pending}>{isEn ? 'Refresh status' : 'Actualizar estado'}</button>
      <Link href={`/${locale}/tienda`}>{isEn ? 'Shop' : 'Tienda'}</Link><Link href={`/${locale}/tours`}>Tours</Link>
    </div>
  </section>;
}

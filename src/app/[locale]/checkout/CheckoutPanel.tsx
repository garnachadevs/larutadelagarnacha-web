'use client';

import { useTranslations } from 'next-intl';
import { useEffect, useRef, useState, useTransition, type FormEvent } from 'react';
import ShippingEstimate from '@/components/layout/ShippingEstimate';
import ShippingAddressFields, { readShippingAddress } from './ShippingAddressFields';
import type { DeliveryInput, ShippingRule } from '@/types/shipping.types';
import Link from 'next/link';
import DemoPayment from './DemoPayment';
import { useRouter } from 'next/navigation';
import { useCartStore } from '@/store/useCartStore';
import { reserveOrder, cancelOrder } from '@/app/actions/orders';
import { cartItemTitle, cartItemDate, hasLegacyCartItem } from '@/lib/cart-display';
import { sizeLabel } from '@/lib/catalog-display';
import { formatTourDate, formatTourPrice } from '@/lib/tour-display';
import type { ReservedOrder, OrderItemInput } from '@/types/order.types';

function Clock({ expires, serverNow }: { expires: string; serverNow: number }) {
  const t = useTranslations('Checkout');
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
    <p className="text-sm">{remaining > 0 ? (t('remainingTime')) : (t('expired'))}</p>
    <p className="text-3xl font-black tabular-nums">{Math.floor(remaining / 60)}:{String(remaining % 60).padStart(2, '0')}</p>
  </div>;
}

export default function CheckoutPanel({ locale, authenticated, order, loadError, serverNow, enabled, rule, pickupSessionIds }: {
  pickupSessionIds: string[];
  rule: ShippingRule | null;
  locale: string; authenticated: boolean; order: ReservedOrder | null; loadError: boolean; serverNow: number; enabled: boolean;
}) {
  const isEn = locale === 'en';
  const t = useTranslations('Checkout');
  const labels = useTranslations('CatalogLabels');
  const cartT = useTranslations('Cart');
  const shippingT = useTranslations('Shipping');
  const router = useRouter();
  const items = useCartStore(s => s.items);
  const openCart = useCartStore(s => s.openCart);
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState('');
  const [pickupId, setPickupId] = useState('');
  const attempt = useRef<{ signature: string; key: string } | null>(null);
  const money = (cents: number) => formatTourPrice(cents, locale);
  const message = (code: string) => {
    switch (code) {
      case 'DIRECCION_INVALIDA': case 'DIRECCION_NO_APLICA': case 'METODO_ENTREGA_INVALIDO': return shippingT('invalidAddress');
      case 'RECOGIDA_NO_DISPONIBLE': return shippingT('pickupUnavailable');
      case 'CONFIG_ENVIO_INVALIDA': return shippingT('unavailable');
      case 'PEDIDO_LEGADO': return shippingT('legacyOrder');
      case 'AUTH_REQUIRED': return t('authRequired');
      case 'RESERVA_ACTIVA_EXISTENTE': return t('activeReservation');
      case 'LUGARES_INSUFICIENTES': case 'TOUR_NO_DISPONIBLE': case 'TOUR_FUERA_DE_VENTA':
        return t('tourUnavailable');
      case 'INVENTARIO_INSUFICIENTE': case 'PRODUCTO_NO_DISPONIBLE':
        return t('productUnavailable');
      case 'CARRITO_INVALIDO': case 'CLAVE_REUTILIZADA':
        return t('invalidCart');
      default: return t('operationFailed');
    }
  };
  function reserve(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (pending || !enabled || !authenticated || !items.length || (hasProducts && !rule)) return;
    const delivery: DeliveryInput = !hasProducts ? { metodo: 'sin_envio', direccion: null }
      : selectedPickup ? { metodo: 'recogida_tour', direccion: null, sesion_tour_id: selectedPickup.id }
      : { metodo: 'domicilio', direccion: readShippingAddress(new FormData(event.currentTarget)) };
    const payload: OrderItemInput[] = items.map(i => ({ tipo: i.type === 'product' ? 'producto' : 'tour', id: i.id, cantidad: i.quantity }));
    const signature = JSON.stringify({ payload, delivery });
    if (!attempt.current || attempt.current.signature !== signature) attempt.current = { signature, key: crypto.randomUUID() };
    const key = attempt.current.key;
    setError('');
    startTransition(async () => {
      try {
        const result = await reserveOrder(key, payload, delivery);
        if (!result.ok) setError(result.code);
        if (result.ok || (!result.ok && result.code === 'RESERVA_VENCIDA')) attempt.current = null;
        // Incluso si falla la respuesta, buscar un pedido existente antes de repetir.
        router.refresh();
      } catch { setError('UNAVAILABLE'); router.refresh(); }
    });
  }
  function cancel() {
    if (!order) return;
    const id = order.id;
    setError('');
    startTransition(async () => {
      try {
        const result = await cancelOrder(id);
        if (!result.ok) setError(result.code);
        else attempt.current = null;
        router.refresh();
      } catch { setError('UNAVAILABLE'); router.refresh(); }
    });
  }
  const subtotal = items.reduce((sum, i) => sum + Math.round(i.price * 100) * i.quantity, 0);
  const hasProducts = items.some(i => i.type === 'product');
  const pickupOptions = hasProducts ? items.filter(i => i.type === 'tour' && pickupSessionIds.includes(i.id)) : [];
  const selectedPickup = pickupOptions.find(i => i.id === pickupId);
  const reservedPickup = order?.items.find(i => i.sesion_tour_id === order.delivery?.sesion_recogida_id && i.tipo === 'tour');
  const merch = items.filter(i => i.type === 'product').reduce((sum, i) => sum + Math.round(i.price * 100) * i.quantity, 0);
  return <section className="mx-auto max-w-3xl px-4 pt-32 pb-20 text-zinc-900 sm:px-6">
    <h1 className="text-3xl font-black sm:text-4xl">{t('title')}</h1>
    <p className="mt-5 rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">{t('demoNotice')}</p>
    {error && <p role="alert" className="mt-4 rounded-xl bg-red-50 p-4 text-sm text-red-700">{message(error)}</p>}
    {loadError ? <p role="alert" className="mt-6 text-red-700">{t('loadError')}</p> : order ? (
      <div className="mt-6 space-y-4 rounded-3xl border border-zinc-200 p-6 shadow-sm">
        <h2 className="text-xl font-black">{t('reservedTitle')}</h2>
        <p className="break-all text-xs text-zinc-500">{order.id}</p>
        <Clock key={`${order.id}:${serverNow}`} expires={order.fecha_expiracion} serverNow={serverNow} />
        <p className="text-xs text-zinc-500">{t('expires')}: {formatTourDate(order.fecha_expiracion, locale)}</p>
        {order.items.map(i => <div key={i.id} className="flex justify-between gap-3 border-b border-zinc-100 py-3">
          <div><p className="font-semibold">{(isEn ? i.nombre_en : i.nombre_es) || i.nombre_es}</p>
            <p className="text-xs text-zinc-500">{i.cantidad} × {money(i.precio_unitario_centavos)} {i.talla ? `· ${sizeLabel(i.talla, labels)}` : ''}</p>
            {i.fecha_inicio_tour && <p className="text-xs text-zinc-500">{formatTourDate(i.fecha_inicio_tour, locale)}</p>}
          </div><span className="font-bold">{money(i.subtotal_centavos)}</span>
        </div>)}
        <div className="flex justify-between gap-3 text-lg font-black"><span>{t('reservedSubtotal')}</span><span>{money(order.subtotal_centavos)}</span></div>
        <p className="text-xs text-zinc-500">{t('cartIndependent')}</p>
        {order.delivery ? <>
          <div className="flex justify-between gap-2 text-sm"><span>{shippingT('shipping')}</span><span>{order.delivery.metodo === 'sin_envio' ? shippingT('notApplicable') : order.delivery.costo_envio_centavos === 0 ? shippingT('free') : money(order.delivery.costo_envio_centavos)}</span></div>
          <div className="flex justify-between gap-2 text-xl font-black"><span>{shippingT('total')}</span><span>{money(order.delivery.total_centavos)}</span></div>
          {order.delivery.metodo === 'recogida_tour' && <div className="rounded-xl bg-orange-50 p-3 text-sm text-orange-900"><p className="font-bold">{shippingT('pickupTitle')}</p>{reservedPickup && <><p>{(isEn ? reservedPickup.nombre_en : reservedPickup.nombre_es) || reservedPickup.nombre_es}</p>{reservedPickup.fecha_inicio_tour && <p>{formatTourDate(reservedPickup.fecha_inicio_tour, locale)}</p>}</>}</div>}
          {order.delivery.direccion && <div className="rounded-xl bg-zinc-50 p-3 text-sm break-words"><p className="font-bold">{shippingT('addressTitle')}</p>
            <p>{order.delivery.direccion.destinatario} · {order.delivery.direccion.telefono}</p>
            <p>{order.delivery.direccion.calle} {order.delivery.direccion.numero_exterior} {order.delivery.direccion.numero_interior}</p>
            <p>{order.delivery.direccion.colonia}, {order.delivery.direccion.municipio}, {order.delivery.direccion.estado}, {order.delivery.direccion.codigo_postal}</p>
            {order.delivery.direccion.referencias && <p>{order.delivery.direccion.referencias}</p>}
          </div>}
          <DemoPayment key={order.id} orderId={order.id} locale={locale} enabled={enabled} />
        </> : <p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">{shippingT('legacyOrder')}</p>}
        <button type="button" disabled={pending || !enabled} onClick={cancel} className="w-full rounded-xl border border-red-200 p-3 font-bold text-red-700 disabled:opacity-50">{t('cancelReservation')}</button>
      </div>
    ) : (
      <div className="mt-6 space-y-4 rounded-3xl border border-zinc-200 p-6 shadow-sm">
        <h2 className="text-xl font-black">{t('cartTitle')}</h2>
        {!items.length && <p className="text-zinc-500">{t('cartEmpty')}</p>}
        {items.some(hasLegacyCartItem) && <p className="text-xs text-amber-800">{cartT('legacyNotice')}</p>}
        {items.map(i => <div key={`${i.type}:${i.id}:${i.selectedSize ?? ''}`} className="flex justify-between gap-3 border-b border-zinc-100 py-3"><div><p className="font-semibold">{cartItemTitle(i, locale, labels)}</p><p className="text-xs text-zinc-500">{i.quantity} × {money(Math.round(i.price * 100))} {i.selectedSize ? `· ${sizeLabel(i.selectedSize, labels)}` : ''}</p>{cartItemDate(i, locale) && <p className="text-xs text-zinc-500">{cartItemDate(i, locale)}</p>}</div><span className="font-bold">{money(Math.round(i.price * 100) * i.quantity)}</span></div>)}
        <div className="flex justify-between gap-3 font-bold"><span>{t('estimatedSubtotal')}</span><span>{money(subtotal)}</span></div>
        {!!items.length && <ShippingEstimate merch={merch} subtotal={subtotal} rule={rule} pickup={!!selectedPickup} />}
        <p className="text-sm text-zinc-500">{t('confirmNotice')}</p>
        <button type="button" onClick={openCart} className="w-full rounded-xl border border-zinc-300 p-3 font-bold">{t('editCart')}</button>
        {!authenticated ? <Link href={`/${locale}/login`} className="block rounded-xl bg-orange-500 p-3 text-center font-bold text-white">{t('signIn')}</Link> : <form onSubmit={reserve} className="space-y-4"><fieldset disabled={pending || !enabled}><div className="space-y-4">{hasProducts && pickupOptions.length > 0 && <div className="space-y-2"><label htmlFor="pickup-session" className="block font-bold">{shippingT('deliveryMethod')}</label><select id="pickup-session" value={selectedPickup?.id ?? ''} onChange={e => setPickupId(e.target.value)} className="w-full rounded-xl border border-zinc-300 bg-white p-3"><option value="">{shippingT('homeDelivery')}</option>{pickupOptions.map(i => <option key={i.id} value={i.id}>{shippingT('pickupOption', { tour: cartItemTitle(i, locale, labels), date: cartItemDate(i, locale) || '' })}</option>)}</select>{selectedPickup && <p className="text-sm text-zinc-600">{shippingT('pickupNotice')}</p>}</div>}{hasProducts && !selectedPickup && <ShippingAddressFields />}<button type="submit" disabled={pending || !items.length || !enabled || (hasProducts && !rule)} className="w-full rounded-xl bg-orange-500 p-3 font-bold text-white disabled:opacity-50">{pending ? t('processing') : t('confirmReservation')}</button></div></fieldset></form>}
      </div>
    )}
    <div className="mt-6 flex flex-wrap gap-4 text-sm font-semibold text-orange-700">
      <button type="button" onClick={() => { setError(''); router.refresh(); }} disabled={pending}>{t('refresh')}</button>
      <Link href={`/${locale}/tienda`}>{t('shop')}</Link><Link href={`/${locale}/tours`}>{t('tours')}</Link>
    </div>
  </section>;
}

import Link from 'next/link';
import { Ticket } from 'lucide-react';
import { isLocalTestPayments } from '@/lib/local-test-environment.mjs';
import { isLocalAuthTest } from '@/lib/auth-captcha';
import { getTranslations } from 'next-intl/server';
import { formatTourDate } from '@/lib/tour-display';
import { colorLabel, sizeLabel } from '@/lib/catalog-display';
import type { OrderHistory } from '@/lib/order-history';

export default async function OrderHistoryList({ history, locale, compact = false }: {
  history: OrderHistory;
  locale: string;
  compact?: boolean;
}) {
  const t = await getTranslations({ locale, namespace: 'Orders' });
  const shipping = await getTranslations({ locale, namespace: 'Shipping' });
  const labels = await getTranslations({ locale, namespace: 'CatalogLabels' });
  const payment = await getTranslations({ locale, namespace: 'Payment' });
  const testPayments = isLocalTestPayments(process.env);
  const money = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX', { style: 'currency', currency: 'MXN', currencyDisplay: 'code' });
  if (history.loadError) return <p role="alert" className="rounded-2xl bg-red-50 p-5 text-sm text-red-800">{t('loadError')}</p>;
  if (!history.orders.length) return <p className="rounded-2xl bg-neutral-50 p-5 text-sm text-neutral-600">{t('empty')}</p>;
  return <div className="space-y-4">
    {history.orders.map(order => {
      const overdue = order.estado === 'reservado' && Date.parse(order.fecha_expiracion) <= history.serverNow;
      const active = order.estado === 'reservado' && !overdue;
      const confirmed = order.estado === 'confirmado_prueba';

      const hasTickets =
        isLocalAuthTest() &&
        confirmed &&
        order.pedido_items.some(item => item.tipo === 'tour');
      const status = overdue ? 'awaitingRelease' : order.estado;
      return <article key={order.id} className="rounded-2xl border border-neutral-200 bg-white p-4 sm:p-5">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0">
            <h3 className="font-bold text-neutral-900">{t('reference', { id: order.id.slice(0, 8).toUpperCase() })}</h3>
            <p className="text-xs text-neutral-500">{formatTourDate(order.fecha_creacion, locale)}</p>
          </div>
          <span className={`rounded-full px-3 py-1 text-xs font-semibold ${confirmed ? 'bg-emerald-100 text-emerald-900' : active ? 'bg-orange-100 text-orange-900' : 'bg-neutral-100 text-neutral-700'}`}>{t(`status.${status}`)}</span>
        </div>
        {confirmed && <p className="mt-2 text-xs text-neutral-700">{t('confirmedTestNotice')}</p>}
        {active && <p className="mt-2 text-xs text-neutral-600">{t('expiresAt', { date: formatTourDate(order.fecha_expiracion, locale) })}</p>}
        {order.fecha_cierre && <p className="mt-2 text-xs text-neutral-600">{t('closedAt', { date: formatTourDate(order.fecha_cierre, locale) })}</p>}
        {!compact && <>
          <p className="mt-3 break-all text-xs text-neutral-500">{t('fullReference', { id: order.id })}</p>
          <ul className="mt-3 divide-y divide-neutral-100">
            {order.pedido_items.map(item => <li key={item.id} className="flex flex-wrap justify-between gap-2 py-3 text-sm">
              <div className="min-w-0">
                <p className="font-semibold text-neutral-800 break-words">{locale === 'en' ? item.nombre_en || item.nombre_es : item.nombre_es}</p>
                <p className="text-xs text-neutral-500">{t(item.tipo === 'tour' ? 'people' : 'units', { count: item.cantidad })} · {money.format(item.precio_unitario_centavos / 100)}</p>
                {item.talla && <p className="text-xs text-neutral-500">{t('size', { size: sizeLabel(item.talla, labels) })}{item.color ? ` · ${colorLabel(item.color, labels)}` : ''}</p>}
                {item.fecha_inicio_tour && <p className="text-xs text-neutral-500">{formatTourDate(item.fecha_inicio_tour, locale)}</p>}
              </div>
              <span className="font-semibold text-neutral-900">{money.format(item.subtotal_centavos / 100)}</span>
            </li>)}
          </ul>
          {!order.pedido_items.length && <p className="mt-2 text-sm text-neutral-600">{t('itemsUnavailable')}</p>}
        </>}
        <div className="mt-3 flex flex-wrap justify-between items-center gap-2 border-t border-neutral-100 pt-3">
          <span className="text-sm text-neutral-600">{t('subtotal')}</span>
          <span className="font-bold text-neutral-900">{money.format(order.subtotal_centavos / 100)}</span>
        </div>
        {order.pedido_entregas ? <div className="space-y-1 text-sm">
          {order.pedido_entregas.metodo === 'recogida_tour' && <p className="font-semibold text-orange-700">{shipping('pickupTitle')}{order.pedido_items.filter(item => item.tipo === 'tour' && item.sesion_tour_id === order.pedido_entregas?.sesion_recogida_id).map(item => <span key={item.id} className="block text-xs font-normal">{(locale === 'en' ? item.nombre_en : item.nombre_es) || item.nombre_es}{item.fecha_inicio_tour ? ` · ${formatTourDate(item.fecha_inicio_tour, locale)}` : ''}</span>)}</p>}
          <div className="flex justify-between gap-2 text-neutral-700"><span>{shipping('shipping')}</span><span>{order.pedido_entregas.metodo === 'sin_envio' ? shipping('notApplicable') : order.pedido_entregas.costo_envio_centavos === 0 ? shipping('free') : money.format(order.pedido_entregas.costo_envio_centavos / 100)}</span></div>
          <div className="flex justify-between gap-2 font-bold text-neutral-900"><span>{shipping('total')}</span><span>{money.format(order.pedido_entregas.total_centavos / 100)}</span></div>
        </div> : <p className="mt-2 text-xs text-neutral-500">{shipping('legacyHistory')}</p>}
        {!compact && testPayments && order.pedido_entregas && <Link prefetch={false} href={`/${locale}/checkout/success?order=${encodeURIComponent(order.id)}`} className="mt-3 block text-sm font-semibold text-sky-700 hover:underline">{payment('verify')}</Link>}
        {hasTickets && (
          <Link
            prefetch={false}
            href={`/${locale}/mis-boletos?pedido=${encodeURIComponent(order.id)}`}
            className="mt-4 inline-flex items-center gap-2 rounded-xl bg-orange-500 px-4 py-3 text-sm font-bold text-white hover:bg-orange-600"
          >
            <Ticket className="h-4 w-4" />
            {t('viewTickets')}
          </Link>
        )}
        {active && <Link href={`/${locale}/checkout`} className="mt-3 inline-block text-sm font-semibold text-orange-700 hover:underline">{t('viewReservation')}</Link>}
      </article>;
    })}
  </div>;
}

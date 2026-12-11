'use client';
import { useLocale, useTranslations } from 'next-intl';
import { estimateShipping, remainingForFreeShipping } from '@/lib/shipping-display';
import { formatTourPrice } from '@/lib/tour-display';
import type { ShippingRule } from '@/types/shipping.types';

export default function ShippingEstimate({ merch, subtotal, rule, dark = false, pickup = false }: {
  merch: number; subtotal: number; rule: ShippingRule | null; dark?: boolean; pickup?: boolean;
}) {
  const t = useTranslations('Shipping');
  const locale = useLocale();
  const money = (cents: number) => formatTourPrice(cents, locale);
  if (merch > 0 && !rule) return <p className="text-sm">{t('unavailable')}</p>;
  const cost = !pickup && merch > 0 && rule ? estimateShipping(merch, rule) : 0;
  const remaining = rule ? remainingForFreeShipping(merch, rule) : 0;
  return <div className="space-y-2 text-sm">
    {!pickup && merch > 0 && rule?.envio_gratis_habilitado && <div className="space-y-1">
      <p>{remaining === 0 ? t('freeReached') : t('remaining', { amount: money(remaining) })}</p>
      <progress aria-label={t('progress')} max={rule.umbral_gratis_centavos + 1} value={Math.min(merch, rule.umbral_gratis_centavos + 1)} className="h-2 w-full accent-orange-500" />
    </div>}
    <div className="flex justify-between gap-2"><span>{t('estimatedShipping')}</span><span>{merch === 0 ? t('notApplicable') : cost === 0 ? t('free') : money(cost)}</span></div>
    <div className="flex justify-between gap-2 text-base font-black"><span>{t('estimatedTotal')}</span><span>{money(subtotal + cost)}</span></div>
    <p className={dark ? 'text-xs text-zinc-400' : 'text-xs text-zinc-500'}>{t('estimateNotice')}</p>
  </div>;
}

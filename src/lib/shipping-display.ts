import type { ShippingRule } from '@/types/shipping.types';

// Solo para estimaciones. El cálculo definitivo se hace en PostgreSQL.
export function estimateShipping(merch: number, rule: ShippingRule): number {
  return merch === 0 || (rule.envio_gratis_habilitado && merch > rule.umbral_gratis_centavos)
    ? 0 : rule.tarifa_centavos;
}
export function remainingForFreeShipping(merch: number, rule: ShippingRule): number {
  return Math.max(0, rule.umbral_gratis_centavos + 1 - merch);
}

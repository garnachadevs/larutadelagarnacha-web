'use client';

import { usePathname } from 'next/navigation';
import type { ShippingRule } from '@/types/shipping.types';
import { CartDrawer } from './CartDrawer';

export function GlobalCart({ rule }: { rule: ShippingRule | null }) {
  const pathname = usePathname();
  // La página experimental /nueva del respaldo ya monta CartDrawer.
  if (/^\/(es|en)\/nueva\/?$/.test(pathname)) return null;
  return <CartDrawer rule={rule} />;
}

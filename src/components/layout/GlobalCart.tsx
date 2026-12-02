'use client';

import { usePathname } from 'next/navigation';
import { CartDrawer } from './CartDrawer';

export function GlobalCart() {
  const pathname = usePathname();
  // La página experimental /nueva del respaldo ya monta CartDrawer.
  if (/^\/(es|en)\/nueva\/?$/.test(pathname)) return null;
  return <CartDrawer />;
}

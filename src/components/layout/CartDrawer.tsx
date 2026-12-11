'use client';

import { useEffect } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { X, Trash2, Box, ShoppingCart } from 'lucide-react';
import Image from 'next/image';
import Link from 'next/link';
import { useLocale, useTranslations } from 'next-intl';
import { usePathname } from 'next/navigation';
import { useCartStore } from '@/store/useCartStore';
import { cartItemTitle, cartItemDate, hasLegacyCartItem } from '@/lib/cart-display';
import { sizeLabel } from '@/lib/catalog-display';
import ShippingEstimate from './ShippingEstimate';
import type { ShippingRule } from '@/types/shipping.types';
import { formatTourPrice } from '@/lib/tour-display';

export function CartDrawer({ rule = null }: { rule?: ShippingRule | null } = {}) {
  const locale = useLocale();
  const t = useTranslations('Cart');
  const labels = useTranslations('CatalogLabels');
  const shippingT = useTranslations('Shipping');
  const pathname = usePathname();
  const { isOpen, closeCart, openCart, items, removeItem, updateQuantity } = useCartStore();
  const total = items.reduce((sum, i) => sum + i.quantity, 0);
  const subtotal = items.reduce((sum, i) => sum + Math.round(i.price * 100) * i.quantity, 0);
  const merch = items.filter(i => i.type === 'product').reduce((sum, i) => sum + Math.round(i.price * 100) * i.quantity, 0);
  const money = (cents: number) => formatTourPrice(cents, locale);
  useEffect(() => {
    if (!isOpen) return;
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') closeCart(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isOpen, closeCart]);
  return <>
    {!isOpen && (total > 0 || /\/(tienda|tours|checkout)(\/|$)/.test(pathname)) && (
      <button type="button" onClick={openCart} aria-label={t('open')} className="fixed bottom-5 left-5 z-[105] inline-flex items-center gap-2 rounded-full bg-zinc-950 px-4 py-3 font-bold text-white shadow-xl">
        <ShoppingCart className="h-5 w-5" /> <span>{total}</span>
      </button>
    )}
    <AnimatePresence>
      {isOpen && <>
        <motion.div initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={closeCart} className="fixed inset-0 z-[150] bg-zinc-950/70 backdrop-blur-sm" />
        <motion.aside role="dialog" aria-label={t('label')} initial={{ x: '100%' }} animate={{ x: 0 }} exit={{ x: '100%' }} transition={{ type: 'spring', damping: 25, stiffness: 200 }} className="fixed right-0 top-0 z-[151] flex h-dvh w-full flex-col border-l border-white/10 bg-zinc-900 text-white shadow-2xl sm:w-[420px]">
          <div className="flex items-center justify-between border-b border-white/10 p-5"><h2 className="text-lg font-black">{t('title')}</h2><button type="button" onClick={closeCart} aria-label={t('close')} className="rounded-full bg-zinc-800 p-2"><X className="h-5 w-5" /></button></div>
          <p className="border-b border-white/10 bg-amber-500/10 p-3 text-xs text-amber-200">{t('notReserved')}</p>
          <div className="flex-1 space-y-4 overflow-y-auto p-5">
            {items.some(hasLegacyCartItem) && <p className="text-xs text-amber-200">{t('legacyNotice')}</p>}
            {items.length === 0 ? <div className="flex h-full flex-col items-center justify-center text-zinc-400"><Box className="mb-3 h-10 w-10" />{t('empty')}</div> : items.map(item => (
              <div key={`${item.type}:${item.id}:${item.selectedSize ?? ''}`} className="flex gap-3 rounded-xl border border-white/5 bg-zinc-950/50 p-3">
                <div className="relative h-16 w-16 shrink-0 overflow-hidden rounded-lg bg-zinc-800"><Image src={item.image || '/brand/product-placeholder.svg'} alt="" fill sizes="64px" className="object-cover" /></div>
                <div className="min-w-0 flex-1">
                  <div className="flex items-start justify-between gap-2"><p className="text-sm font-bold">{cartItemTitle(item, locale, labels)}</p><button type="button" aria-label={t('remove')} onClick={() => removeItem(item.id, item.selectedSize)}><Trash2 className="h-4 w-4 text-zinc-400 hover:text-red-400" /></button></div>
                  {item.selectedSize && <p className="mt-1 text-xs text-zinc-400">{t('size')}: {sizeLabel(item.selectedSize, labels)}</p>}
                  {cartItemDate(item, locale) && <p className="mt-1 text-xs text-zinc-400">{cartItemDate(item, locale)}</p>}
                  <div className="mt-3 flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2 rounded-lg bg-zinc-800 p-1">
                      <button type="button" aria-label={t('decrease')} className="h-7 w-7 rounded hover:bg-zinc-700" onClick={() => updateQuantity(item.id, item.quantity - 1, item.selectedSize)}>−</button>
                      <span className="text-sm font-semibold">{item.quantity}</span>
                      <button type="button" aria-label={t('increase')} disabled={total >= 20 || item.quantity >= (item.type === 'tour' ? 7 : 10)} className="h-7 w-7 rounded hover:bg-zinc-700 disabled:opacity-30" onClick={() => updateQuantity(item.id, item.quantity + 1, item.selectedSize)}>+</button>
                    </div><span className="text-xs font-bold">{money(Math.round(item.price * 100) * item.quantity)}</span>
                  </div>
                </div>
              </div>
            ))}
          </div>
          <div className="space-y-3 border-t border-white/10 bg-zinc-950 p-5">
            <div className="flex justify-between gap-2 font-black"><span>{t('estimatedSubtotal')}</span><span>{money(subtotal)}</span></div>
            {!!items.length && <ShippingEstimate merch={merch} subtotal={subtotal} rule={rule} dark />}
            {merch > 0 && items.some(i => i.type === 'tour') && <p className="text-xs text-orange-200">{shippingT('pickupCartHint')}</p>}
            <Link href={`/${locale}/checkout`} onClick={closeCart} className="block w-full rounded-xl bg-orange-500 py-4 text-center font-bold text-white hover:bg-orange-600">{t('review')}</Link>
          </div>
        </motion.aside>
      </>}
    </AnimatePresence>
  </>;
}

'use client';

import { useEffect } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { X, Trash2, Box, ShoppingCart } from 'lucide-react';
import Image from 'next/image';
import Link from 'next/link';
import { useLocale } from 'next-intl';
import { usePathname } from 'next/navigation';
import { useCartStore } from '@/store/useCartStore';
import { formatTourPrice } from '@/lib/tour-display';

export function CartDrawer() {
  const locale = useLocale();
  const isEn = locale === 'en';
  const pathname = usePathname();
  const { isOpen, closeCart, openCart, items, removeItem, updateQuantity } = useCartStore();
  const total = items.reduce((sum, i) => sum + i.quantity, 0);
  const subtotal = items.reduce((sum, i) => sum + Math.round(i.price * 100) * i.quantity, 0);
  const hasProducts = items.some(i => i.type === 'product');
  const money = (cents: number) => formatTourPrice(cents, locale);
  useEffect(() => {
    if (!isOpen) return;
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') closeCart(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isOpen, closeCart]);
  return <>
    {!isOpen && (total > 0 || /\/(tienda|tours|checkout)(\/|$)/.test(pathname)) && (
      <button type="button" onClick={openCart} aria-label={isEn ? 'Open cart' : 'Abrir carrito'} className="fixed bottom-5 left-5 z-[105] inline-flex items-center gap-2 rounded-full bg-zinc-950 px-4 py-3 font-bold text-white shadow-xl">
        <ShoppingCart className="h-5 w-5" /> <span>{total}</span>
      </button>
    )}
    <AnimatePresence>
      {isOpen && <>
        <motion.div initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={closeCart} className="fixed inset-0 z-[150] bg-zinc-950/70 backdrop-blur-sm" />
        <motion.aside role="dialog" aria-label={isEn ? 'Shopping cart' : 'Carrito de compras'} initial={{ x: '100%' }} animate={{ x: 0 }} exit={{ x: '100%' }} transition={{ type: 'spring', damping: 25, stiffness: 200 }} className="fixed right-0 top-0 z-[151] flex h-dvh w-full flex-col border-l border-white/10 bg-zinc-900 text-white shadow-2xl sm:w-[420px]">
          <div className="flex items-center justify-between border-b border-white/10 p-5"><h2 className="text-lg font-black">{isEn ? 'Your cart' : 'Tu carrito'}</h2><button type="button" onClick={closeCart} aria-label={isEn ? 'Close' : 'Cerrar'} className="rounded-full bg-zinc-800 p-2"><X className="h-5 w-5" /></button></div>
          <p className="border-b border-white/10 bg-amber-500/10 p-3 text-xs text-amber-200">{isEn ? 'Cart items are not reserved yet. Availability is checked at checkout.' : 'Los artículos del carrito aún no están apartados. La disponibilidad se verifica al confirmar la reserva.'}</p>
          <div className="flex-1 space-y-4 overflow-y-auto p-5">
            {items.length === 0 ? <div className="flex h-full flex-col items-center justify-center text-zinc-400"><Box className="mb-3 h-10 w-10" />{isEn ? 'Your cart is empty.' : 'Tu carrito está vacío.'}</div> : items.map(item => (
              <div key={`${item.type}:${item.id}:${item.selectedSize ?? ''}`} className="flex gap-3 rounded-xl border border-white/5 bg-zinc-950/50 p-3">
                <div className="relative h-16 w-16 shrink-0 overflow-hidden rounded-lg bg-zinc-800"><Image src={item.image || '/brand/product-placeholder.svg'} alt="" fill sizes="64px" className="object-cover" /></div>
                <div className="min-w-0 flex-1">
                  <div className="flex items-start justify-between gap-2"><p className="text-sm font-bold">{item.title}</p><button type="button" aria-label={isEn ? 'Remove item' : 'Quitar artículo'} onClick={() => removeItem(item.id, item.selectedSize)}><Trash2 className="h-4 w-4 text-zinc-400 hover:text-red-400" /></button></div>
                  {item.selectedSize && <p className="mt-1 text-xs text-zinc-400">{isEn ? 'Size' : 'Talla'}: {item.selectedSize}</p>}
                  {item.tourDate && <p className="mt-1 text-xs text-zinc-400">{item.tourDate}</p>}
                  <div className="mt-3 flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2 rounded-lg bg-zinc-800 p-1">
                      <button type="button" aria-label={isEn ? 'Decrease quantity' : 'Disminuir cantidad'} className="h-7 w-7 rounded hover:bg-zinc-700" onClick={() => updateQuantity(item.id, item.quantity - 1, item.selectedSize)}>−</button>
                      <span className="text-sm font-semibold">{item.quantity}</span>
                      <button type="button" aria-label={isEn ? 'Increase quantity' : 'Aumentar cantidad'} disabled={total >= 20 || item.quantity >= (item.type === 'tour' ? 7 : 10)} className="h-7 w-7 rounded hover:bg-zinc-700 disabled:opacity-30" onClick={() => updateQuantity(item.id, item.quantity + 1, item.selectedSize)}>+</button>
                    </div><span className="text-xs font-bold">{money(Math.round(item.price * 100) * item.quantity)}</span>
                  </div>
                </div>
              </div>
            ))}
          </div>
          <div className="space-y-3 border-t border-white/10 bg-zinc-950 p-5">
            <div className="flex justify-between gap-2 font-black"><span>{isEn ? 'Estimated subtotal' : 'Subtotal estimado'}</span><span>{money(subtotal)}</span></div>
            {hasProducts && <p className="text-xs text-zinc-400">{isEn ? 'Shipping and tour pickup are not yet quoted.' : 'Envío y entrega en tour pendientes de cotizar.'}</p>}
            <Link href={`/${locale}/checkout`} onClick={closeCart} className="block w-full rounded-xl bg-orange-500 py-4 text-center font-bold text-white hover:bg-orange-600">{isEn ? 'Review reservation' : 'Revisar reservación'}</Link>
          </div>
        </motion.aside>
      </>}
    </AnimatePresence>
  </>;
}

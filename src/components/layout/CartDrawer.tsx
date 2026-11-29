'use client';

import React, { useEffect } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { X, Trash2, ShieldCheck, Box, Flame } from 'lucide-react';
import { useCartStore } from '@/store/useCartStore';
import Image from 'next/image';

export const CartDrawer: React.FC = () => {
  const { 
    isOpen, 
    closeCart, 
    items, 
    removeItem, 
    updateQuantity,
    reservationSecondsLeft,
    tickTimer,
    getCartMetrics 
  } = useCartStore();

  const { subtotal, isBundleActive, shippingCost, finalTotal, hasTour } = getCartMetrics();

  useEffect(() => {
    let interval: NodeJS.Timeout;
    if (reservationSecondsLeft !== null) {
      interval = setInterval(tickTimer, 1000);
    }
    return () => clearInterval(interval);
  }, [reservationSecondsLeft, tickTimer]);

  const formatTime = (seconds: number) => {
    const mins = Math.floor(seconds / 60);
    const secs = seconds % 60;
    return `${mins}:${secs < 10 ? '0' : ''}${secs}`;
  };

  return (
    <AnimatePresence>
      {isOpen && (
        <>
          <motion.div 
            initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }}
            onClick={closeCart}
            className="fixed inset-0 bg-zinc-950/80 backdrop-blur-sm z-[120]"
          />
          <motion.div 
            initial={{ x: '100%' }} animate={{ x: 0 }} exit={{ x: '100%' }}
            transition={{ type: 'spring', damping: 25, stiffness: 200 }}
            className="fixed top-0 right-0 h-full w-full sm:w-[400px] bg-zinc-900 border-l border-white/10 z-[130] flex flex-col shadow-2xl"
          >
            <div className="p-5 border-b border-white/10 flex items-center justify-between bg-zinc-950/50">
              <h2 className="text-lg font-black text-white">Tu Orden</h2>
              <button onClick={closeCart} className="p-2 bg-zinc-800 hover:bg-zinc-700 rounded-full text-zinc-400 hover:text-white transition-colors">
                <X className="w-4 h-4" />
              </button>
            </div>

            {hasTour && reservationSecondsLeft !== null && (
              <div className="bg-amber-500/10 border-b border-amber-500/20 p-3 flex flex-col items-center justify-center text-center">
                <p className="text-amber-400 text-xs font-bold uppercase tracking-wider mb-1 flex items-center gap-1">
                  <Flame className="w-3.5 h-3.5" /> Lugares apartados temporalmente
                </p>
                <div className="text-2xl font-black text-white tabular-nums tracking-tight">
                  {formatTime(reservationSecondsLeft)}
                </div>
                <p className="text-[10px] text-zinc-400 mt-1">Completa el pago antes de que expire el tiempo.</p>
              </div>
            )}

            <div className="flex-1 overflow-y-auto p-5 space-y-4">
              {items.length === 0 ? (
                <div className="h-full flex flex-col items-center justify-center text-zinc-500">
                  <Box className="w-12 h-12 mb-3 opacity-50" />
                  <p>Tu carrito está vacío.</p>
                </div>
              ) : (
                items.map((item) => (
                  <div key={`${item.id}-${item.selectedSize || ''}`} className="flex gap-4 p-3 bg-zinc-950/50 rounded-xl border border-white/5">
                    <Image
                      src={item.image}
                      alt={item.title}
                      width={64}
                      height={64}
                      className="w-16 h-16 shrink-0 rounded-lg object-cover"
                    />
                    <div className="flex-1">
                      <div className="flex justify-between items-start">
                        <h4 className="text-sm font-bold text-white line-clamp-2 leading-tight">{item.title}</h4>
                        <button onClick={() => removeItem(item.id, item.selectedSize)} className="text-zinc-500 hover:text-rose-500 ml-2">
                          <Trash2 className="w-4 h-4" />
                        </button>
                      </div>
                      {item.selectedSize && <p className="text-xs text-zinc-400 mt-0.5">Talla: {item.selectedSize}</p>}
                      {item.tourDate && <p className="text-[10px] text-zinc-500 mt-1">{item.tourDate}</p>}
                      <div className="flex items-center justify-between mt-2">
                        <div className="flex items-center gap-2 bg-zinc-800 rounded-lg p-0.5">
                          <button onClick={() => updateQuantity(item.id, item.quantity - 1, item.selectedSize)} className="w-6 h-6 flex items-center justify-center text-white font-bold hover:bg-zinc-700 rounded">-</button>
                          <span className="text-xs font-bold text-white w-4 text-center">{item.quantity}</span>
                          <button onClick={() => updateQuantity(item.id, item.quantity + 1, item.selectedSize)} className="w-6 h-6 flex items-center justify-center text-white font-bold hover:bg-zinc-700 rounded">+</button>
                        </div>
                        <span className="text-sm font-black text-white">${item.price * item.quantity}</span>
                      </div>
                    </div>
                  </div>
                ))
              )}
            </div>

            {items.length > 0 && (
              <div className="p-5 border-t border-white/10 bg-zinc-950">
                {isBundleActive && (
                  <div className="mb-4 flex items-center gap-2 p-3 bg-emerald-500/10 border border-emerald-500/20 rounded-lg text-emerald-400 text-xs font-bold">
                    <ShieldCheck className="w-4 h-4 shrink-0" />
                    ¡Bundle detectado! Tu merch será entregada el día del tour (Envío $0).
                  </div>
                )}
                <div className="space-y-2 mb-4 text-sm">
                  <div className="flex justify-between text-zinc-400"><span>Subtotal</span><span>${subtotal}</span></div>
                  <div className="flex justify-between text-zinc-400">
                    <span>Envío</span>
                    <span className={isBundleActive ? 'text-emerald-400 font-bold' : ''}>
                      {shippingCost === 0 ? 'Gratis' : `$${shippingCost}`}
                    </span>
                  </div>
                  <div className="flex justify-between text-white text-lg font-black pt-2 border-t border-white/10">
                    <span>Total</span><span>${finalTotal} MXN</span>
                  </div>
                </div>
                <button className="w-full py-4 rounded-xl bg-white text-zinc-950 font-black text-base hover:bg-zinc-200 transition-colors shadow-[0_0_20px_rgba(255,255,255,0.2)]">
                  Pago próximamente
                </button>
              </div>
            )}
          </motion.div>
        </>
      )}
    </AnimatePresence>
  );
};
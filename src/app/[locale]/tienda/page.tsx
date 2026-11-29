'use client';

import React, { useState } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { ShoppingBag, Star, ShieldCheck, Check, X, Loader2, Truck, MapPin } from 'lucide-react';
import { Footer } from '@/components/layout/Footer';
import { CartDrawer } from '@/components/layout/CartDrawer';
import { HelpChat } from '@/components/layout/HelpChat';
// import { useCartStore } from '@/store/useCartStore'; // Lo omitimos para usar compra directa

const PRODUCTS = [
  {
    id: 'p-1',
    title: 'Playera Oversize "Letras Trompo"',
    price: 420,
    image: '/1.jpg',
    tag: 'Más Vendida',
    description: 'Diseño tipográfico clásico que forma la silueta de nuestro amado trompo al pastor. Puro orgullo garnachero.',
  },
  {
    id: 'p-2',
    title: 'Playera Oversize "Santo Patrono"',
    price: 420,
    image: '/2.jpg',
    tag: 'Nuevo Drop',
    description: 'El santo patrono de los tacos iluminando tu camino. Perdóname nutriólogo, por esta vida gorda.',
  },
  {
    id: 'p-3',
    title: 'Playera Oversize "Sello Perdóname"',
    price: 420,
    image: '/3.jpg',
    tag: 'Clásico',
    description: 'El sello oficial de la comunidad. Diseño circular tipo vintage para representar al barrio donde vayas.',
  }
];

const SIZES = ['S', 'M', 'L', 'XL'];

export default function TiendaPage() {
  const [selectedSizes, setSelectedSizes] = useState<Record<string, string>>({
    'p-1': 'M',
    'p-2': 'M',
    'p-3': 'M',
  });

  // Estados para el Modal de Compra Directa
  const [isCheckoutOpen, setIsCheckoutOpen] = useState(false);
  const [selectedProduct, setSelectedProduct] = useState<(typeof PRODUCTS[0] & { size: string }) | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [shippingMethod, setShippingMethod] = useState('envio'); // 'envio' o 'tour'

  const handleSizeSelect = (productId: string, size: string) => {
    setSelectedSizes(prev => ({ ...prev, [productId]: size }));
  };

  const handleBuyClick = (product: typeof PRODUCTS[0]) => {
    setSelectedProduct({
      ...product,
      size: selectedSizes[product.id]
    });
    setShippingMethod('envio'); // Reset por defecto
    setIsCheckoutOpen(true);
  };

  const handleCheckoutSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    setIsSubmitting(true);
    
    // Simulamos el proceso de pago con Mercado Pago (1.5 segundos)
    setTimeout(() => {
      // Redirigimos a la página de éxito
      window.location.href = '/checkout/success';
    }, 1500);
  };

  // Cálculo de total
  const shippingCost = shippingMethod === 'envio' ? 99 : 0;
  const totalAmount = selectedProduct ? selectedProduct.price + shippingCost : 0;

  return (
    <main className="min-h-screen bg-white font-sans selection:bg-orange-500/30 selection:text-orange-900 relative">
      

      {/* 1. HERO SECTION TIENDA */}
      <section className="pt-32 pb-16 px-4 sm:px-6 lg:px-8 max-w-7xl mx-auto border-b border-zinc-200">
        <div className="flex flex-col md:flex-row md:items-end justify-between gap-8">
          <div className="max-w-3xl">
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-orange-50 border border-orange-200 text-orange-600 text-xs font-bold tracking-wide uppercase mb-4 shadow-sm">
              <ShoppingBag className="w-3.5 h-3.5" />
              <span>Tienda Oficial</span>
            </div>
            <motion.h1 
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              className="text-4xl md:text-6xl font-black text-zinc-900 tracking-tight leading-tight mb-4"
            >
              Streetwear <span className="text-orange-500">Garnachero</span>
            </motion.h1>
            <motion.p 
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ delay: 0.1 }}
              className="text-lg text-zinc-600 leading-relaxed max-w-2xl"
            >
              Corte oversize, 100% algodón de alto gramaje y estampados resistentes a la grasa de tus tacos favoritos. Vístete de barrio.
            </motion.p>
          </div>
          
          <motion.div 
            initial={{ opacity: 0, x: 20 }}
            animate={{ opacity: 1, x: 0 }}
            transition={{ delay: 0.2 }}
            className="flex items-center gap-3 bg-zinc-50 border border-zinc-200 p-4 rounded-2xl"
          >
            <ShieldCheck className="w-8 h-8 text-emerald-500" />
            <div>
              <p className="text-sm font-black text-zinc-900">Calidad Premium</p>
              <p className="text-xs text-zinc-500">Envíos a todo México</p>
            </div>
          </motion.div>
        </div>
      </section>

      {/* 2. GRID DE PRODUCTOS */}
      <section className="py-20 bg-zinc-50 min-h-screen">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-8">
            {PRODUCTS.map((product, idx) => (
              <motion.article 
                key={product.id}
                initial={{ opacity: 0, y: 20 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true }}
                transition={{ delay: idx * 0.1 }}
                className="bg-white border border-zinc-200 rounded-3xl overflow-hidden shadow-sm hover:shadow-xl hover:border-orange-300 transition-all duration-300 flex flex-col group"
              >
                <div className="h-80 relative overflow-hidden bg-zinc-950 flex items-center justify-center p-6">
                  <div className="absolute top-4 left-4 z-10">
                    <span className="inline-flex items-center gap-1.5 px-3 py-1 bg-white/90 backdrop-blur-sm text-zinc-900 text-[10px] font-black uppercase tracking-wider rounded-lg shadow-sm">
                      <Star className="w-3 h-3 text-orange-500 fill-current" />
                      {product.tag}
                    </span>
                  </div>
                  <img 
                    src={product.image} 
                    alt={product.title} 
                    className="w-full h-full object-contain group-hover:scale-105 transition-transform duration-500 drop-shadow-2xl"
                  />
                </div>

                <div className="p-6 flex flex-col flex-1">
                  <div className="flex justify-between items-start mb-2">
                    <div>
                      <p className="text-[10px] font-bold text-zinc-400 uppercase tracking-widest mb-1">Color: Negro • Oversize</p>
                      <h3 className="text-lg font-black text-zinc-900 leading-tight group-hover:text-orange-500 transition-colors">
                        {product.title}
                      </h3>
                    </div>
                    <p className="text-2xl font-black text-zinc-900">
                      ${product.price} <span className="text-xs text-zinc-500 font-bold">MXN</span>
                    </p>
                  </div>
                  
                  <p className="text-sm text-zinc-500 mb-6 flex-1">
                    {product.description}
                  </p>

                  <div className="mb-6">
                    <div className="flex justify-between items-center mb-2">
                      <span className="text-xs font-bold text-zinc-700">Selecciona tu talla:</span>
                      <a href="#" className="text-[10px] font-bold text-orange-500 underline underline-offset-2">Guía de tallas</a>
                    </div>
                    <div className="flex gap-2">
                      {SIZES.map(size => (
                        <button
                          key={size}
                          onClick={() => handleSizeSelect(product.id, size)}
                          className={`flex-1 py-2 rounded-xl text-sm font-bold border transition-all ${
                            selectedSizes[product.id] === size
                              ? 'bg-zinc-900 text-white border-zinc-900 shadow-md'
                              : 'bg-white text-zinc-600 border-zinc-200 hover:border-zinc-400 hover:bg-zinc-50'
                          }`}
                        >
                          {size}
                        </button>
                      ))}
                    </div>
                  </div>

                  <button 
                    onClick={() => handleBuyClick(product)}
                    className="w-full py-4 rounded-xl font-black text-sm transition-all flex items-center justify-center gap-2 bg-orange-500 hover:bg-orange-600 text-white shadow-lg shadow-orange-500/20"
                  >
                    <ShoppingBag className="w-5 h-5" />
                    Comprar ahora — ${product.price}
                  </button>
                </div>
              </motion.article>
            ))}
          </div>
        </div>
      </section>

      {/* MODAL DE CHECKOUT / COMPRA DIRECTA */}
      <AnimatePresence>
        {isCheckoutOpen && selectedProduct && (
          <div className="fixed inset-0 z-[70] flex items-center justify-center p-4 bg-zinc-950/60 backdrop-blur-sm">
            <motion.div
              initial={{ opacity: 0, scale: 0.95, y: 20 }}
              animate={{ opacity: 1, scale: 1, y: 0 }}
              exit={{ opacity: 0, scale: 0.95, y: 20 }}
              className="bg-white rounded-3xl shadow-2xl w-full max-w-lg overflow-hidden relative max-h-[90vh] overflow-y-auto"
            >
              <button 
                onClick={() => !isSubmitting && setIsCheckoutOpen(false)}
                className="absolute top-4 right-4 text-zinc-400 hover:text-zinc-900 bg-zinc-100 hover:bg-zinc-200 p-2 rounded-full transition-colors z-10"
              >
                <X className="w-5 h-5" />
              </button>

              <div className="p-8">
                <div className="mb-6 border-b border-zinc-100 pb-6">
                  <p className="text-[10px] font-bold text-orange-500 uppercase tracking-widest mb-1">Completa tu pedido</p>
                  <h3 className="text-xl font-black text-zinc-900 leading-tight pr-8">{selectedProduct.title}</h3>
                  <p className="text-sm font-bold text-zinc-500 mt-1">Talla: <span className="text-zinc-900">{selectedProduct.size}</span></p>
                </div>

                <form onSubmit={handleCheckoutSubmit} className="space-y-4">
                  {/* Datos de contacto */}
                  <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                    <div>
                      <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">Nombre completo</label>
                      <input type="text" required disabled={isSubmitting} placeholder="Ej. Juan Pérez" className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 focus:ring-2 focus:ring-orange-200 outline-none transition-all text-zinc-900" />
                    </div>
                    <div>
                      <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">Teléfono</label>
                      <input type="tel" required disabled={isSubmitting} placeholder="55 1234 5678" className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 focus:ring-2 focus:ring-orange-200 outline-none transition-all text-zinc-900" />
                    </div>
                  </div>
                  <div>
                    <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">Correo electrónico</label>
                    <input type="email" required disabled={isSubmitting} placeholder="tucorreo@ejemplo.com" className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 focus:ring-2 focus:ring-orange-200 outline-none transition-all text-zinc-900" />
                  </div>

                  {/* Método de Entrega */}
                  <div className="pt-4 border-t border-zinc-100">
                    <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-3">Método de entrega</label>
                    <div className="grid grid-cols-2 gap-3 mb-4">
                      <div 
                        onClick={() => !isSubmitting && setShippingMethod('envio')}
                        className={`p-3 rounded-xl border cursor-pointer transition-all ${shippingMethod === 'envio' ? 'bg-orange-50 border-orange-500 ring-1 ring-orange-500' : 'bg-white border-zinc-200 hover:border-zinc-300'}`}
                      >
                        <Truck className={`w-5 h-5 mb-2 ${shippingMethod === 'envio' ? 'text-orange-500' : 'text-zinc-400'}`} />
                        <p className="text-xs font-bold text-zinc-900">A domicilio</p>
                        <p className="text-[10px] text-zinc-500">+$99 MXN</p>
                      </div>
                      <div 
                        onClick={() => !isSubmitting && setShippingMethod('tour')}
                        className={`p-3 rounded-xl border cursor-pointer transition-all ${shippingMethod === 'tour' ? 'bg-orange-50 border-orange-500 ring-1 ring-orange-500' : 'bg-white border-zinc-200 hover:border-zinc-300'}`}
                      >
                        <MapPin className={`w-5 h-5 mb-2 ${shippingMethod === 'tour' ? 'text-orange-500' : 'text-zinc-400'}`} />
                        <p className="text-xs font-bold text-zinc-900">Entrega en Tour</p>
                        <p className="text-[10px] text-zinc-500">Gratis ($0)</p>
                      </div>
                    </div>
                  </div>

                  {/* Dirección solo si es envío a domicilio */}
                  <AnimatePresence>
                    {shippingMethod === 'envio' && (
                      <motion.div
                        initial={{ opacity: 0, height: 0 }}
                        animate={{ opacity: 1, height: 'auto' }}
                        exit={{ opacity: 0, height: 0 }}
                        className="overflow-hidden space-y-4"
                      >
                        <div>
                          <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">Calle y Número</label>
                          <input type="text" required={shippingMethod === 'envio'} disabled={isSubmitting} placeholder="Av. Insurgentes Sur 123, Int 4" className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 outline-none transition-all text-zinc-900" />
                        </div>
                        <div className="grid grid-cols-2 gap-4">
                          <div>
                            <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">Colonia</label>
                            <input type="text" required={shippingMethod === 'envio'} disabled={isSubmitting} className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 outline-none transition-all text-zinc-900" />
                          </div>
                          <div>
                            <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">Código Postal</label>
                            <input type="text" required={shippingMethod === 'envio'} disabled={isSubmitting} className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 outline-none transition-all text-zinc-900" />
                          </div>
                        </div>
                      </motion.div>
                    )}
                  </AnimatePresence>

                  <button 
                    type="submit"
                    disabled={isSubmitting}
                    className="w-full py-4 mt-6 bg-zinc-900 hover:bg-black disabled:bg-zinc-700 text-white font-black rounded-xl transition-all shadow-lg flex justify-center items-center gap-2"
                  >
                    {isSubmitting ? (
                      <>
                        <Loader2 className="w-5 h-5 animate-spin" />
                        Procesando pago...
                      </>
                    ) : (
                      <>Pagar Ahora — ${totalAmount} MXN</>
                    )}
                  </button>
                </form>
              </div>
            </motion.div>
          </div>
        )}
      </AnimatePresence>

      <Footer />
      <CartDrawer />
      <HelpChat />
    </main>
  );
}
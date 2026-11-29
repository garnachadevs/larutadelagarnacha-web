'use client';

import React from 'react';
import { motion } from 'framer-motion';
import { Flame, ArrowRight, Sparkles, MapPin } from 'lucide-react';
import { MARQUEE_STATS } from '@/mocks/homeData';

export const HeroBannerAlt: React.FC = () => {
  return (
    <section className="relative min-h-[92vh] pt-28 pb-20 flex flex-col justify-between overflow-hidden bg-white select-none">
      
      <div className="relative z-10 max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 my-auto pt-8 pb-12">
        <div className="max-w-4xl mx-auto text-center">
          
          <motion.h1
            initial={{ opacity: 0, y: 24 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6, delay: 0.1 }}
            className="text-4xl sm:text-6xl lg:text-7xl font-black tracking-tight text-zinc-900 leading-[1.05]"
          >
            No solo veas dónde comer. Vívelo en la calle.
          </motion.h1>

          <motion.p
            initial={{ opacity: 0, y: 24 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6, delay: 0.2 }}
            className="mt-6 text-base sm:text-xl text-zinc-600 max-w-3xl mx-auto leading-relaxed font-normal"
          >
            El ecosistema oficial de <strong className="text-zinc-900">La Ruta de la Garnacha</strong>:
            reserva <strong className="text-zinc-900 font-semibold">Tours Guiados</strong> en grupos
            pequeños, desbloquea descuentos en todo el país con tu{' '}
            <strong className="text-zinc-900 font-semibold">Tienda Garnachera </strong> y
            explora el <strong className="text-zinc-900 font-semibold">Mapa del Garnachómetro</strong>.
          </motion.p>

          <motion.div
            initial={{ opacity: 0, y: 24 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6, delay: 0.3 }}
            className="mt-10 flex flex-col sm:flex-row items-center justify-center gap-4"
          >
            {/* Botón naranja más suave (orange-400) para hacer match con el header */}
            <motion.a
              href="#tours"
              whileHover={{ scale: 1.03 }}
              whileTap={{ scale: 0.98 }}
              className="w-full sm:w-auto inline-flex items-center justify-center gap-3 px-8 py-4 rounded-2xl bg-orange-400 hover:bg-orange-500 text-white font-black text-base transition-colors"
            >
              <Flame className="w-5 h-5 fill-current" />
              <span>Explorar Tours Garnacheros</span>
              <ArrowRight className="w-5 h-5" />
            </motion.a>
          </motion.div>

          <motion.div
            initial={{ opacity: 0, y: 30 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.7, delay: 0.4 }}
            className="mt-14 grid grid-cols-1 md:grid-cols-3 gap-4 text-left"
          >
            <a href="#tours" className="group p-5 rounded-2xl bg-zinc-50 border border-zinc-200 hover:border-zinc-300 transition-colors">
              <div className="flex items-center justify-between mb-2">
                <span className="inline-flex items-center gap-1.5 text-xs font-bold uppercase tracking-wider text-zinc-700">
                  <Flame className="w-4 h-4 text-orange-400" /> Experiencias en Vivo
                </span>
                <span className="text-[11px] px-2 py-0.5 rounded-full bg-zinc-200 text-zinc-700 font-semibold">
                  Cupos limitados
                </span>
              </div>
              <h3 className="text-zinc-900 font-bold text-base transition-colors">Tours en Xochimilco, Centro y Tepito</h3>
              <p className="text-zinc-600 text-xs mt-1 leading-relaxed">
                Suma tu Playera o Credencial al reservar y recíbela en mano el día del tour con <strong className="text-zinc-900">envío $0</strong>.
              </p>
            </a>

            <a href="#tienda" className="group p-5 rounded-2xl bg-zinc-50 border border-zinc-200 hover:border-zinc-300 transition-colors">
              <div className="flex items-center justify-between mb-2">
                <span className="inline-flex items-center gap-1.5 text-xs font-bold uppercase tracking-wider text-zinc-700">
                  <Sparkles className="w-4 h-4 text-orange-400" /> TiendaFoodie Oficial
                </span>
                <span className="text-[11px] px-2 py-0.5 rounded-full bg-zinc-200 text-zinc-700 font-semibold">
                  +17 Estados y NY
                </span>
              </div>
              <h3 className="text-zinc-900 font-bold text-base transition-colors">Credencial Garnachera & Merch</h3>
              <p className="text-zinc-600 text-xs mt-1 leading-relaxed">
                Descuentos en cientos de taquerías, salsas artesanales y ropa streetwear edición limitada.
              </p>
            </a>

            <a href="#contenido" className="group p-5 rounded-2xl bg-zinc-50 border border-zinc-200 hover:border-zinc-300 transition-colors">
              <div className="flex items-center justify-between mb-2">
                <span className="inline-flex items-center gap-1.5 text-xs font-bold uppercase tracking-wider text-zinc-700">
                  <MapPin className="w-4 h-4 text-orange-400" /> Garnachómetro
                </span>
                <span className="text-[11px] px-2 py-0.5 rounded-full bg-zinc-200 text-zinc-700 font-semibold">
                  Mapa Interactivo
                </span>
              </div>
              <h3 className="text-zinc-900 font-bold text-base transition-colors">Del Video de YouTube a la Esquina</h3>
              <p className="text-zinc-600 text-xs mt-1 leading-relaxed">
                Ubica cada puesto reseñado o súmate al tour que pasa exactamente por esa zona.
              </p>
            </a>
          </motion.div>
        </div>
      </div>

      <div className="relative z-10 border-y border-zinc-200 bg-zinc-50 py-3.5 overflow-hidden">
        <motion.div
          className="flex whitespace-nowrap gap-12 items-center"
          animate={{ x: ['0%', '-50%'] }}
          transition={{ repeat: Infinity, ease: 'linear', duration: 28 }}
        >
          {[...MARQUEE_STATS, ...MARQUEE_STATS].map((stat, idx) => (
            <div key={idx} className="inline-flex items-center gap-3 text-xs sm:text-sm font-extrabold tracking-wider text-zinc-600 uppercase">
              <span>{stat}</span>
              <span className="text-orange-400">•</span>
            </div>
          ))}
        </motion.div>
      </div>
    </section>
  );
};
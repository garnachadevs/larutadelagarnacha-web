'use client';

import React, { useState } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { useTranslations, useLocale } from 'next-intl';
import { MessageCircle } from 'lucide-react';

interface DiccionarioItem {
  id: number;
  palabra: string;
  meaningKey: 'garnacha' | 'bajon' | 'joya' | 'conCopia';
  significadoEs: string;
  significadoEn: string;
}

export const AlburesSection: React.FC = () => {
  const t = useTranslations('Albures');
  const locale = useLocale();
  const [activeCard, setActiveCard] = useState<number | null>(null);

  const diccionario: DiccionarioItem[] = [
    {
      id: 1,
      palabra: 'Garnacha',
      meaningKey: 'garnacha',
      significadoEs:
        'Comida callejera mexicana, usualmente frita en comal, a base de masa de maíz y mucha salsa.',
      significadoEn:
        'Mexican street food, usually griddled or fried, made with corn masa and plenty of salsa.',
    },
    {
      id: 2,
      palabra: 'El Bajón',
      meaningKey: 'bajon',
      significadoEs:
        'Hambre intensa y urgente que da después de la fiesta. Requiere tacos al pastor obligatoriamente.',
      significadoEn:
        'Intense, urgent hunger that hits after a night out. Requires al pastor tacos without exception.',
    },
    {
      id: 3,
      palabra: 'Joya',
      meaningKey: 'joya',
      significadoEs:
        'Un puesto de comida excepcional que pocos conocen. Un tesoro escondido del barrio.',
      significadoEn:
        'An outstanding street food spot few people know about. A hidden neighborhood gem.',
    },
    {
      id: 4,
      palabra: 'Con copia',
      meaningKey: 'conCopia',
      significadoEs:
        'Pedir un taco con doble tortilla para que amarre y no se rompa con la grasa.',
      significadoEn:
        "Ordering a taco with a double tortilla so it holds together and doesn't break from the grease.",
    },
  ];

  const getSignificado = (item: DiccionarioItem) => {
    const fallback = locale === 'en' ? item.significadoEn : item.significadoEs;
    try {
      const value = t(`meanings.${item.meaningKey}`);
      if (!value || value.includes('Albures.meanings.')) {
        return fallback;
      }
      return value;
    } catch {
      return fallback;
    }
  };

  return (
    <section className="py-24 bg-zinc-950 relative overflow-hidden">
      <div className="max-w-6xl mx-auto px-4 sm:px-6 lg:px-8">

        {/* ENCABEZADO TRADUCIDO SIN ETIQUETA SUPERIOR */}
        <div className="text-center mb-16 relative z-10">
          <h2 className="text-4xl md:text-5xl font-black text-white mb-4 uppercase tracking-tight">
            {t('title')}
          </h2>
          <p className="text-lg text-zinc-400 max-w-2xl mx-auto">
            {t('subtitle')}
          </p>
        </div>

        {/* TARJETAS INTERACTIVAS (REVEAL) */}
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-6 relative z-10">
          {diccionario.map((item, index) => (
            <motion.div
              key={item.id}
              initial={{ opacity: 0, y: 30 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ duration: 0.5, delay: index * 0.1 }}
              onMouseEnter={() => setActiveCard(item.id)}
              onMouseLeave={() => setActiveCard(null)}
              onClick={() =>
                setActiveCard((prev) => (prev === item.id ? null : item.id))
              }
              className="relative h-64 bg-zinc-900 rounded-3xl p-6 cursor-pointer border border-zinc-800 hover:border-orange-500/50 transition-colors overflow-hidden group"
            >
              <div className="absolute inset-0 bg-gradient-to-br from-orange-500/10 to-transparent opacity-0 group-hover:opacity-100 transition-opacity" />

              <div className="h-full flex flex-col justify-center items-center text-center relative z-10">
                <AnimatePresence mode="wait">
                  {activeCard === item.id ? (
                    <motion.p
                      key={`significado-${locale}`}
                      initial={{ opacity: 0, scale: 0.8 }}
                      animate={{ opacity: 1, scale: 1 }}
                      exit={{ opacity: 0, scale: 0.8 }}
                      className="text-zinc-300 text-sm leading-relaxed font-medium"
                    >
                      {getSignificado(item)}
                    </motion.p>
                  ) : (
                    <motion.h3
                      key="palabra"
                      initial={{ opacity: 0, scale: 0.8 }}
                      animate={{ opacity: 1, scale: 1 }}
                      exit={{ opacity: 0, scale: 0.8 }}
                      className="text-2xl font-black text-white uppercase tracking-wide"
                    >
                      {item.palabra}
                    </motion.h3>
                  )}
                </AnimatePresence>
              </div>
            </motion.div>
          ))}
        </div>

        {/* BOTÓN TRADUCIDO */}
        <div className="mt-16 text-center relative z-10">
          <motion.button
            type="button"
            whileHover={{ scale: 1.05 }}
            whileTap={{ scale: 0.95 }}
            className="inline-flex items-center gap-2 px-8 py-4 bg-orange-500 text-white font-bold rounded-2xl hover:bg-orange-600 shadow-lg shadow-orange-500/20 transition-colors cursor-pointer"
          >
            <MessageCircle className="w-5 h-5" />
            {t('button')}
          </motion.button>
        </div>

        {/* Decoración de fondo */}
        <div className="absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 w-[800px] h-[800px] bg-orange-500/5 rounded-full blur-3xl pointer-events-none" />
      </div>
    </section>
  );
};

export default AlburesSection;
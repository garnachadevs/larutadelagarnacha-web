'use client';

import React from 'react';
import { motion } from 'framer-motion';
import { Flame, Clock, MapPin, ShoppingCart } from 'lucide-react';
import { useCartStore } from '@/store/useCartStore';
import Image from 'next/image';

// Datos de Tours Limpios
const TOURS_DATA = [
  {
    id: 't1',
    title: 'Ruta Chinampera & Garnacha Ancestral',
    location: 'XOCHIMILCO',
    duration: '5 horas',
    price: 1250,
    date: 'Este Sábado 10:00 AM',
    image: 'https://images.unsplash.com/photo-1565299624946-b28f40a0ae38?auto=format&fit=crop&w=600&q=80',
    description: 'Navega por los canales probando tlacoyos de maíz azul y quesadillas gigantes.',
  },
  {
    id: 't2',
    title: 'Nocturno de Tacos, Suadero y Callejones',
    location: 'CENTRO',
    duration: '3.5 horas',
    price: 890,
    date: 'Este Viernes 7:30 PM',
    image: 'https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?auto=format&fit=crop&w=600&q=80',
    description: 'El recorrido definitivo por el corazón de CDMX: desde tacos dorados hasta los mejores...',
  },
  {
    id: 't3',
    title: 'Safari Garnachero en el Barrio Bravo',
    location: 'TEPITO',
    duration: '4 horas',
    price: 950,
    date: 'Domingo 11:30 AM',
    image: 'https://images.unsplash.com/photo-1504674900247-0877df9cc836?auto=format&fit=crop&w=600&q=80',
    description: 'Entra como local al barrio con más sabor de México. Comida épica e historia.',
  },
];

export const ToursSection: React.FC = () => {
  const openCart = useCartStore((state) => state.openCart);

  return (
    <section id="tours" className="py-24 bg-zinc-950 relative selection:bg-rose-500/30">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
        
        {/* Cabecera Limpia */}
        <div className="mb-12 flex flex-col md:flex-row md:items-end justify-between gap-6">
          <div>
            <div className="inline-flex items-center gap-2 text-rose-500 mb-3">
              <Flame className="w-5 h-5 fill-current" />
              <h2 className="text-3xl font-black text-white tracking-tight">
                Tours Garnacheros
              </h2>
            </div>
            <p className="text-zinc-400 text-sm max-w-xl">
              Recorridos guiados por el equipo oficial. Cupos ultra limitados para mantener la experiencia real y segura en los barrios.
            </p>
          </div>
          
          <div className="flex gap-2">
            {['Todos', 'Xochimilco', 'Centro', 'Tepito'].map((filter, i) => (
              <button 
                key={filter}
                className={`px-4 py-1.5 rounded-full text-xs font-bold transition-colors ${
                  i === 0 
                    ? 'bg-rose-600 text-white' 
                    : 'bg-zinc-900 border border-zinc-800 text-zinc-400 hover:text-white hover:bg-zinc-800'
                }`}
              >
                {filter}
              </button>
            ))}
          </div>
        </div>

        {/* Tarjetas de Tours sin Brillos (Diseño Plano) */}
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
          {TOURS_DATA.map((tour, index) => (
            <motion.div
              key={tour.id}
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ delay: index * 0.1 }}
              className="group bg-zinc-900 border border-zinc-800 rounded-3xl overflow-hidden flex flex-col hover:border-zinc-600 transition-colors"
            >
              
              {/* Contenedor de Imagen Limpio */}
              <div className="relative h-48 sm:h-56 overflow-hidden">
                <Image
                  src={tour.image}
                  alt={tour.title}
                  fill
                  sizes="(max-width: 768px) 100vw, (max-width: 1024px) 50vw, 33vw"
                  className="object-cover group-hover:scale-105 transition-transform duration-700"
                />
                <div className="absolute inset-0 bg-gradient-to-t from-zinc-900 via-transparent to-transparent" />
                
                {/* Etiqueta Promocional Limpia */}
                <div className="absolute bottom-3 left-3 bg-emerald-950/80 border border-emerald-900 text-emerald-400 text-[10px] font-bold px-2 py-1 rounded backdrop-blur-sm flex items-center gap-1.5">
                  <div className="w-1.5 h-1.5 rounded-full bg-emerald-500 animate-pulse" />
                  Envío $0 en Merch con este tour
                </div>
              </div>

              {/* Contenido Limpio */}
              <div className="p-5 sm:p-6 flex flex-col flex-1">
                
                <div className="flex items-center justify-between text-[10px] font-bold text-zinc-500 mb-3 uppercase tracking-wider">
                  <span className="flex items-center gap-1.5 text-orange-400">
                    <MapPin className="w-3.5 h-3.5" /> {tour.location}
                  </span>
                  <span className="flex items-center gap-1.5">
                    <Clock className="w-3.5 h-3.5" /> {tour.duration}
                  </span>
                </div>

                <h3 className="text-lg font-bold text-white mb-2 leading-tight group-hover:text-rose-400 transition-colors">
                  {tour.title}
                </h3>
                
                <p className="text-zinc-400 text-xs line-clamp-2 mb-6">
                  {tour.description}
                </p>

                <div className="mt-auto">
                  <div className="flex items-end justify-between mb-4 border-b border-zinc-800 pb-4">
                    <div>
                      <p className="text-[10px] text-zinc-500 uppercase tracking-wider mb-0.5 font-semibold">Costo por persona</p>
                      <div className="flex items-baseline gap-1">
                        <span className="text-2xl font-black text-white">${tour.price}</span>
                        <span className="text-xs text-zinc-500 font-bold">MXN</span>
                      </div>
                    </div>
                    <div className="text-right">
                      <p className="text-[10px] text-zinc-400 font-semibold">{tour.date}</p>
                    </div>
                  </div>

                  <button 
                    onClick={openCart}
                    className="w-full flex items-center justify-center gap-2 bg-white hover:bg-zinc-200 text-black py-3 rounded-xl font-bold text-sm transition-colors"
                  >
                    <ShoppingCart className="w-4 h-4" />
                    Apartar Lugar (10 min)
                  </button>
                </div>
              </div>
            </motion.div>
          ))}
        </div>

      </div>
    </section>
  );
};
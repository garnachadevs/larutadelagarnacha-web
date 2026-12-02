'use client';

import Image from 'next/image';
import { useState } from 'react';
import { motion } from 'framer-motion';
import {
  Coffee, ShieldCheck, Bus,
  Footprints, Beer, ArrowRight, CalendarHeart
} from 'lucide-react';
import { useTranslations, useLocale } from 'next-intl';
import ToursMotionShowcase from '@/components/home/ToursMotionShowcase';

import type { CatalogTour } from '@/types/tour.types';
import { formatTourPrice } from '@/lib/tour-display';
import TourDatesDialog from './TourDatesDialog';

export default function ToursPageClient({ tours, initialRoute }: { tours: CatalogTour[]; initialRoute?: string }) {
  const t = useTranslations('ToursPage');
  const locale = useLocale();
  const isEn = locale === 'en';
  const [selectedSlug, setSelectedSlug] = useState<string | null>(initialRoute ?? null);
  const selectedTour = tours.find(tour => tour.slug === selectedSlug);

  return (
    <main className="min-h-screen bg-white font-sans selection:bg-orange-500/30 selection:text-orange-900 relative">

      {/* 1. HERO SECTION */}
      <section className="pt-32 pb-12 px-4 sm:px-6 lg:px-8 max-w-7xl mx-auto">
        <div className="text-center max-w-4xl mx-auto">
          <motion.h1
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            className="text-4xl md:text-6xl font-black text-zinc-900 tracking-tight leading-tight mb-6"
          >
            {t('heroTitle1')}<span className="text-orange-500">{t('heroTitleHighlight')}</span>
          </motion.h1>
          <motion.p
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ delay: 0.1 }}
            className="text-lg md:text-xl text-zinc-600 leading-relaxed"
          >
            {t('heroSubtitle')}
          </motion.p>
        </div>
      </section>

      {/* 2. LOS TOURS (DAILIES) */}
      <section className="pt-8 pb-24 bg-white" id="dailies">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
          <div className="mb-12 text-center">
            <h2 className="text-3xl font-black text-zinc-900 mb-4">{t('dailiesTitle')}</h2>
            <p className="text-zinc-600">{isEn ? 'Explore the routes and their scheduled dates.' : 'Explora las rutas y sus fechas programadas.'}</p>
          </div>

          <div className="mb-6 rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-800">{isEn ? 'Test catalog. No real bookings or payments are available yet.' : 'Catálogo de pruebas. Aún no se realizan reservaciones ni pagos reales.'}</div>
          {tours.length === 0 && <p className="text-center text-zinc-500">{isEn ? 'No routes available.' : 'No hay rutas disponibles.'}</p>}
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-8">
            {tours.map((tour, idx) => (
              <motion.article
                key={tour.id}
                initial={{ opacity: 0, y: 20 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true }}
                transition={{ delay: idx * 0.1 }}
                className="bg-white border border-zinc-200 rounded-3xl overflow-hidden shadow-sm hover:shadow-xl transition-shadow flex flex-col group"
              >
                <div className="h-56 relative overflow-hidden bg-zinc-100">
                  <Image
                    src={tour.image}
                    alt={tour.title}
                    fill
                    sizes="(max-width: 768px) 100vw, (max-width: 1024px) 50vw, 33vw"
                    className="object-cover group-hover:scale-105 transition-transform duration-500"
                  />
                </div>

                <div className="p-6 flex flex-col flex-1">
                  <h3 className="text-xl font-black text-zinc-900 mb-3 leading-tight group-hover:text-orange-500 transition-colors">
                    {tour.title}
                  </h3>
                  <p className="text-sm text-zinc-600 mb-6 flex-1">
                    {tour.description}
                  </p>

                  <div className="pt-4 border-t border-zinc-100 flex items-center justify-between">
                    <div>
                      <p className="text-[10px] uppercase font-bold text-zinc-400 tracking-wider">{t('allInclusive')}</p>
                      <p className="text-lg font-black text-zinc-900">{tour.priceCents === null ? (isEn ? 'No available dates' : 'Sin fechas disponibles') : `${isEn ? 'From' : 'Desde'} ${formatTourPrice(tour.priceCents, locale)}`}</p>
                    </div>
                    <button
                      type="button"
                       onClick={() => setSelectedSlug(tour.slug)}
                      className="px-5 py-2.5 bg-zinc-900 hover:bg-black text-white text-sm font-bold rounded-xl transition-colors cursor-pointer"
                    >
                      {isEn ? 'View dates' : 'Ver fechas'}
                    </button>
                  </div>
                </div>
              </motion.article>
            ))}
          </div>
        </div>
      </section>

      {/* 3. LOGÍSTICA Y EXPERIENCIA (DEBAJO DE LOS TOURS) */}
      <section className="py-16 bg-zinc-50 border-t border-zinc-200">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
          <div className="grid grid-cols-2 md:grid-cols-4 gap-6">
            <div className="bg-white p-6 rounded-2xl border border-zinc-200 shadow-sm flex flex-col items-center text-center">
              <div className="w-12 h-12 bg-orange-100 text-orange-500 rounded-full flex items-center justify-center mb-4">
                <Coffee className="w-6 h-6" />
              </div>
              <h3 className="font-black text-zinc-900 mb-2">{t('logistics.startTitle')}</h3>
              <p className="text-xs text-zinc-600">{t('logistics.startDesc')}</p>
            </div>

            <div className="bg-white p-6 rounded-2xl border border-zinc-200 shadow-sm flex flex-col items-center text-center relative overflow-hidden">
              <div className="absolute top-0 right-0 bg-red-600 text-white text-[9px] font-bold px-2 py-1 rounded-bl-lg">{t('logistics.criticalBadge')}</div>
              <div className="w-12 h-12 bg-emerald-100 text-emerald-600 rounded-full flex items-center justify-center mb-4">
                <ShieldCheck className="w-6 h-6" />
              </div>
              <h3 className="font-black text-zinc-900 mb-2">{t('logistics.kitTitle')}</h3>
              <p className="text-xs text-zinc-600">{t('logistics.kitDesc')}</p>
            </div>

            <div className="bg-white p-6 rounded-2xl border border-zinc-200 shadow-sm flex flex-col items-center text-center">
              <div className="w-12 h-12 bg-blue-100 text-blue-600 rounded-full flex items-center justify-center mb-4">
                <Bus className="w-6 h-6" />
              </div>
              <h3 className="font-black text-zinc-900 mb-2">{t('logistics.transportTitle')}</h3>
              <p className="text-xs text-zinc-600">{t('logistics.transportDesc')}</p>
            </div>

            <div className="bg-white p-6 rounded-2xl border border-zinc-200 shadow-sm flex flex-col items-center text-center">
              <div className="w-12 h-12 bg-amber-100 text-amber-600 rounded-full flex items-center justify-center mb-4">
                <Footprints className="w-6 h-6" />
              </div>
              <h3 className="font-black text-zinc-900 mb-2">{t('logistics.routeTitle')}</h3>
              <p className="text-xs text-zinc-600">{isEn ? 'Group size and duration depend on the scheduled route.' : 'El tamaño del grupo y la duración dependen de la ruta programada.'}</p>
            </div>
          </div>
        </div>
      </section>

      {/* EXPLORADOR INTERACTIVO DEBAJO DE LA LOGÍSTICA */}
      <ToursMotionShowcase tours={tours} onSelectTour={setSelectedSlug} />

      {/* 4. PRIVADOS Y CORPORATIVOS */}
      <section className="py-24 bg-zinc-900 text-white border-y border-zinc-800 relative overflow-hidden" id="especiales">
        <div className="absolute inset-0 opacity-10 bg-[url('https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?auto=format&fit=crop&w=1920&q=80')] bg-cover bg-center mix-blend-overlay"></div>
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 relative z-10">
          <div className="grid grid-cols-1 md:grid-cols-2 gap-12 items-center">
            <div className="bg-zinc-800/50 backdrop-blur-md border border-zinc-700 p-8 md:p-12 rounded-3xl">
              <CalendarHeart className="w-10 h-10 text-orange-500 mb-6" />
              <h2 className="text-3xl font-black mb-4">{t('customTitle')}</h2>
              <p className="text-zinc-400 mb-8 leading-relaxed">
                {t('customDesc')}
              </p>
              <button className="inline-flex items-center gap-2 bg-orange-500 hover:bg-orange-600 text-white px-6 py-3 rounded-xl font-bold transition-colors cursor-pointer">
                {t('customBtn')} <ArrowRight className="w-4 h-4" />
              </button>
            </div>

            <div className="flex flex-col justify-center items-start md:pl-8">
              <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-yellow-500/10 border border-yellow-500/20 text-yellow-500 text-xs font-bold tracking-wide uppercase mb-6">
                <Beer className="w-3.5 h-3.5" />
                <span>{t('sponsorBadge')}</span>
              </div>
              <h2 className="text-4xl font-black mb-6">{t('toastTitle')}</h2>
              <p className="text-zinc-400 mb-8 leading-relaxed text-lg">
                {t('toastDesc1')}<strong className="text-yellow-500">Cerveza Victoria</strong>{t('toastDesc2')}
              </p>
              <div className="flex gap-4 items-center opacity-70">
                <div className="relative w-40 h-12">
                  <Image
                    src="https://upload.wikimedia.org/wikipedia/commons/1/18/Victoria_cerveza_logo.png"
                    alt="Cerveza Victoria"
                    fill
                    sizes="160px"
                    className="object-contain object-left grayscale hover:grayscale-0 transition-all duration-300"
                  />
                </div>
              </div>
            </div>
          </div>
        </div>
      </section>

      {selectedTour && (
        <TourDatesDialog key={selectedTour.id} tour={selectedTour} locale={locale} onClose={() => setSelectedSlug(null)} />
      )}
    </main>
  );
}

'use client';

import Image from 'next/image';
import { useRouter } from 'next/navigation';
import React, { useState } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { 
  Coffee, ShieldCheck, Bus, 
  Footprints, Beer, ArrowRight, CalendarHeart, X, Loader2
} from 'lucide-react';
import { useTranslations, useLocale } from 'next-intl';
import ToursMotionShowcase from '@/components/home/ToursMotionShowcase';

export default function ToursPage() {
  const t = useTranslations('ToursPage');
  const locale = useLocale();
  const router = useRouter();

  const DAILIES_TOURS = [
    {
      id: 't-centro',
      title: t('tours.centro.title'),
      image: 'https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?auto=format&fit=crop&w=800&q=80',
      description: t('tours.centro.description'),
    },
    {
      id: 't-tepito',
      title: t('tours.tepito.title'),
      image: 'https://images.unsplash.com/photo-1504674900247-0877df9cc836?auto=format&fit=crop&w=800&q=80',
      description: t('tours.tepito.description'),
    },
    {
      id: 't-coyoacan',
      title: t('tours.coyoacan.title'),
      image: 'https://images.unsplash.com/photo-1565299624946-b28f40a0ae38?auto=format&fit=crop&w=800&q=80',
      description: t('tours.coyoacan.description'),
    },
    {
      id: 't-merced',
      title: t('tours.merced.title'),
      image: 'https://images.unsplash.com/photo-1584916201218-f4242ceb4809?auto=format&fit=crop&w=800&q=80',
      description: t('tours.merced.description'),
    },
    {
      id: 't-narvarte',
      title: t('tours.narvarte.title'),
      image: 'https://images.unsplash.com/photo-1615870216519-2f9fa575fa5c?auto=format&fit=crop&w=800&q=80',
      description: t('tours.narvarte.description'),
    },
    {
      id: 't-ultimate',
      title: t('tours.ultimate.title'),
      image: 'https://images.unsplash.com/photo-1564758564527-b97d79cb27c1?auto=format&fit=crop&w=800&q=80',
      description: t('tours.ultimate.description'),
    }
  ];

  // Estados para el Modal de Reservación
  const [isBookingOpen, setIsBookingOpen] = useState(false);
  const [selectedTour, setSelectedTour] = useState<{title: string, id: string} | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);

  const openBookingModal = (tour: typeof DAILIES_TOURS[0]) => {
    setSelectedTour(tour);
    setIsBookingOpen(true);
  };

  const handleSelectShowcaseTour = (motionTourId: string) => {
    const idMap: Record<string, string> = {
      'centro-historico': 't-centro',
      'merced-jamaica': 't-merced',
      'tepito': 't-tepito',
      'coyoacan': 't-coyoacan',
      'narvarte': 't-narvarte',
      'ultimate-taco': 't-ultimate',
    };
    const matchedTour =
      DAILIES_TOURS.find((item) => item.id === idMap[motionTourId]) ??
      DAILIES_TOURS[0];
    openBookingModal(matchedTour);
  };

  
  const handleBookingSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    setIsSubmitting(true);

    // Simulación temporal de Mercado Pago
    setTimeout(() => {
      router.push(`/${locale}/checkout/success`);
    }, 1500);
  };
  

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
            <p className="text-zinc-600">{t('dailiesSubtitle')}</p>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-8">
            {DAILIES_TOURS.map((tour, idx) => (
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
                      <p className="text-2xl font-black text-zinc-900">$1,550 <span className="text-sm font-bold text-zinc-500">MXN</span></p>
                    </div>
                    <button 
                      onClick={() => openBookingModal(tour)}
                      className="px-5 py-2.5 bg-zinc-900 hover:bg-black text-white text-sm font-bold rounded-xl transition-colors cursor-pointer"
                    >
                      {t('bookBtn')}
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
              <p className="text-xs text-zinc-600">{t('logistics.routeDesc')}</p>
            </div>
          </div>
        </div>
      </section>

      {/* EXPLORADOR INTERACTIVO DEBAJO DE LA LOGÍSTICA */}
      <ToursMotionShowcase onSelectTour={handleSelectShowcaseTour} />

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

      {/* MODAL DE RESERVACIÓN */}
      <AnimatePresence>
        {isBookingOpen && selectedTour && (
          <div className="fixed inset-0 z-[70] flex items-center justify-center p-4 bg-zinc-950/60 backdrop-blur-sm">
            <motion.div
              initial={{ opacity: 0, scale: 0.95, y: 20 }}
              animate={{ opacity: 1, scale: 1, y: 0 }}
              exit={{ opacity: 0, scale: 0.95, y: 20 }}
              className="bg-white rounded-3xl shadow-2xl w-full max-w-lg overflow-hidden relative"
            >
              <button 
                onClick={() => !isSubmitting && setIsBookingOpen(false)}
                className="absolute top-4 right-4 text-zinc-400 hover:text-zinc-900 bg-zinc-100 hover:bg-zinc-200 p-2 rounded-full transition-colors z-10 cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>

              <div className="p-8">
                <div className="mb-6 border-b border-zinc-100 pb-6">
                  <p className="text-[10px] font-bold text-orange-500 uppercase tracking-widest mb-1">{t('modal.subtitle')}</p>
                  <h3 className="text-xl font-black text-zinc-900 leading-tight">{selectedTour.title}</h3>
                </div>

                <form onSubmit={handleBookingSubmit} className="space-y-4">
                  <div>
                    <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">{t('modal.nameLabel')}</label>
                    <input 
                      type="text" 
                      required
                      disabled={isSubmitting}
                      placeholder={t('modal.namePlaceholder')}
                      className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 focus:ring-2 focus:ring-orange-200 outline-none transition-all text-zinc-900"
                    />
                  </div>
                  
                  <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                    <div>
                      <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">{t('modal.emailLabel')}</label>
                      <input 
                        type="email" 
                        required
                        disabled={isSubmitting}
                        placeholder={t('modal.emailPlaceholder')}
                        className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 focus:ring-2 focus:ring-orange-200 outline-none transition-all text-zinc-900"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">{t('modal.phoneLabel')}</label>
                      <input 
                        type="tel" 
                        required
                        disabled={isSubmitting}
                        placeholder={t('modal.phonePlaceholder')}
                        className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 focus:ring-2 focus:ring-orange-200 outline-none transition-all text-zinc-900"
                      />
                    </div>
                  </div>

                  <div className="grid grid-cols-2 gap-4">
                    <div>
                      <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">{t('modal.dateLabel')}</label>
                      <input 
                        type="date" 
                        required
                        disabled={isSubmitting}
                        className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 focus:ring-2 focus:ring-orange-200 outline-none transition-all text-zinc-900"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-bold text-zinc-700 uppercase tracking-wide mb-1.5">{t('modal.spotsLabel')}</label>
                      <select 
                        required
                        disabled={isSubmitting}
                        className="w-full px-4 py-3 rounded-xl bg-zinc-50 border border-zinc-200 focus:border-orange-500 focus:ring-2 focus:ring-orange-200 outline-none transition-all text-zinc-900"
                      >
                        <option value="1">{t('modal.spot1')}</option>
                        <option value="2">{t('modal.spot2')}</option>
                        <option value="3">{t('modal.spot3')}</option>
                        <option value="4">{t('modal.spot4')}</option>
                        <option value="5">{t('modal.spot5')}</option>
                        <option value="6">{t('modal.spot6')}</option>
                        <option value="7">{t('modal.spot7')}</option>
                      </select>
                    </div>
                  </div>

                  <button 
                    type="submit"
                    disabled={isSubmitting}
                    className="w-full py-4 mt-4 bg-orange-500 hover:bg-orange-600 disabled:bg-orange-400 text-white font-black rounded-xl transition-all shadow-lg shadow-orange-500/20 flex justify-center items-center gap-2 cursor-pointer"
                  >
                    {isSubmitting ? (
                      <>
                        <Loader2 className="w-5 h-5 animate-spin" />
                        {t('modal.submitting')}
                      </>
                    ) : (
                      <>{t('modal.confirm')}</>
                    )}
                  </button>
                </form>
              </div>
            </motion.div>
          </div>
        )}
      </AnimatePresence>

    </main>
  );
}
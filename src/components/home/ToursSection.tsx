'use client';

import React from 'react';
import { motion } from 'framer-motion';
import { useLocale, useTranslations } from 'next-intl';
import Link from 'next/link';
import { ArrowRight } from 'lucide-react';

interface FeaturedTour {
  id: string;
  slug: string;
  image: string;
  titleEs: string;
  titleEn: string;
  descEs: string;
  descEn: string;
  priceLabel: string;
  ctaEs: string;
  ctaEn: string;
}

const FEATURED_TOURS: FeaturedTour[] = [
  {
    id: 'centro-historico',
    slug: 'centro-historico',
    image: '/img/1.jpg',
    titleEs: 'Centro Histórico',
    titleEn: 'Historic Center',
    descEs:
      'Tradición, historia y antojitos legendarios en el corazón de la CDMX con guías locales.',
    descEn:
      'Tradition, history, and legendary street bites in the heart of CDMX with local guides.',
    priceLabel: '$1,550 MXN',
    ctaEs: 'Reservar tour',
    ctaEn: 'Book tour',
  },
  {
    id: 'la-merced-jamaica',
    slug: 'la-merced-jamaica',
    image: '/img/4.jpg',
    titleEs: 'La Merced + Jamaica',
    titleEn: 'La Merced + Jamaica',
    descEs:
      'Un recorrido monumental por los mercados más grandes y sabrosos de la ciudad.',
    descEn:
      'A monumental walk through two of the city’s biggest and most flavorful markets.',
    priceLabel: '$1,550 MXN',
    ctaEs: 'Reservar tour',
    ctaEn: 'Book tour',
  },
  {
    id: 'ultimate-taco-tour',
    slug: 'ultimate-taco-tour',
    image: '/img/6.jpg',
    titleEs: 'Ultimate Taco Tour',
    titleEn: 'Ultimate Taco Tour',
    descEs:
      'La experiencia definitiva combinando las mejores paradas del asfalto y sabor callejero.',
    descEn:
      'The ultimate experience combining top street stops and bold neighborhood flavors.',
    priceLabel: '$1,550 MXN',
    ctaEs: 'Reservar tour',
    ctaEn: 'Book tour',
  },
];

export const ToursSection: React.FC = () => {
  const t = useTranslations('Tours');
  const locale = useLocale();
  const isEn = locale === 'en';

  const safeHeading = (key: string, fallback: string) => {
    try {
      const value = t(key);
      return value && !value.includes('Tours.') ? value : fallback;
    } catch {
      return fallback;
    }
  };

  return (
    <section className="py-20 bg-white text-neutral-900">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
        {/* TÍTULO PRINCIPAL LIMPIO SIN ETIQUETA SUPERIOR */}
        <div className="text-center mb-12">
          <h2 className="text-3xl sm:text-4xl md:text-5xl font-black text-neutral-900 uppercase tracking-tight">
            {safeHeading(
              'mostBookedTitle',
              isEn ? 'Most Booked Tours' : 'Los tours más reservados'
            )}
          </h2>
        </div>

        {/* 3 TARJETAS MÁS LARGAS: SOLO LA DEL MEDIO CON FONDO OSCURO / COLOR */}
        <div className="grid grid-cols-1 md:grid-cols-3 gap-6 items-stretch">
          {FEATURED_TOURS.map((tour, index) => {
            const isCenterCard = index === 1;
            const title = isEn ? tour.titleEn : tour.titleEs;
            const description = isEn ? tour.descEn : tour.descEs;
            const ctaText = isEn ? tour.ctaEn : tour.ctaEs;

            if (isCenterCard) {
              return (
                <motion.article
                  key={tour.id}
                  initial={{ opacity: 0, y: 18 }}
                  whileInView={{ opacity: 1, y: 0 }}
                  viewport={{ once: true }}
                  transition={{ duration: 0.4, delay: index * 0.08 }}
                  className="group relative rounded-[28px] overflow-hidden bg-neutral-950 text-white min-h-[520px] sm:min-h-[560px] flex flex-col justify-end p-6 sm:p-7 shadow-lg"
                >
                  <img
                    src={tour.image}
                    alt={title}
                    className="absolute inset-0 w-full h-full object-cover object-center opacity-75 group-hover:scale-105 transition-transform duration-500"
                  />
                  <div
                    aria-hidden="true"
                    className="absolute inset-0 bg-gradient-to-t from-neutral-950 via-neutral-950/65 to-neutral-950/20"
                  />

                  <div className="relative z-10 space-y-3.5">
                    <div className="flex items-center justify-between gap-2">
                      <span className="inline-block bg-orange-500 text-white text-xs font-extrabold px-3 py-1 rounded-full">
                        {tour.priceLabel}
                      </span>
                      <span className="text-[11px] font-bold uppercase tracking-wider text-orange-300">
                        {isEn ? 'Most Popular' : 'Más pedido'}
                      </span>
                    </div>

                    <h3 className="text-2xl font-black tracking-tight text-white">
                      {title}
                    </h3>

                    <p className="text-sm text-neutral-200 leading-relaxed">
                      {description}
                    </p>

                    <div className="pt-3 flex items-center justify-between">
                      <span className="text-[11px] font-semibold uppercase tracking-wider text-neutral-300">
                        {isEn ? 'Per person' : 'Por persona'}
                      </span>

                      <Link
                        href={`/${locale}/tours?route=${tour.slug}`}
                        className="inline-flex items-center gap-1.5 px-4 py-2 rounded-full bg-orange-500 hover:bg-orange-600 text-white text-xs font-bold transition-colors"
                      >
                        <span>{ctaText}</span>
                        <ArrowRight className="w-3.5 h-3.5" />
                      </Link>
                    </div>
                  </div>
                </motion.article>
              );
            }

            return (
              <motion.article
                key={tour.id}
                initial={{ opacity: 0, y: 18 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true }}
                transition={{ duration: 0.4, delay: index * 0.08 }}
                className="group rounded-[28px] bg-white border border-neutral-200/90 p-4 sm:p-5 min-h-[520px] sm:min-h-[560px] flex flex-col justify-between shadow-sm hover:shadow-md transition-shadow"
              >
                <div className="space-y-5">
                  <div className="relative rounded-[20px] overflow-hidden bg-neutral-100 h-64 sm:h-72">
                    <img
                      src={tour.image}
                      alt={title}
                      className="w-full h-full object-cover object-top group-hover:scale-105 transition-transform duration-500"
                    />
                    <span className="absolute top-3 right-3 bg-orange-500 text-white text-xs font-extrabold px-3 py-1 rounded-full shadow-xs">
                      {tour.priceLabel}
                    </span>
                  </div>

                  <div className="px-1 space-y-2.5">
                    <h3 className="text-xl sm:text-2xl font-black tracking-tight text-neutral-900">
                      {title}
                    </h3>
                    <p className="text-sm text-neutral-600 leading-relaxed">
                      {description}
                    </p>
                  </div>
                </div>

                <div className="px-1 pt-5 mt-6 border-t border-neutral-100 flex items-center justify-between">
                  <span className="text-[11px] font-semibold uppercase tracking-wider text-neutral-400">
                    {isEn ? 'Per person' : 'Por persona'}
                  </span>

                  <Link
                    href={`/${locale}/tours?route=${tour.slug}`}
                    className="inline-flex items-center gap-1.5 px-4 py-2 rounded-full bg-neutral-900 hover:bg-neutral-800 text-white text-xs font-bold transition-colors"
                  >
                    <span>{ctaText}</span>
                    <ArrowRight className="w-3.5 h-3.5" />
                  </Link>
                </div>
              </motion.article>
            );
          })}
        </div>
      </div>
    </section>
  );
};


export default ToursSection;
'use client';

import Image from 'next/image';
import React from 'react';
import { motion } from 'framer-motion';
import { useTranslations } from 'next-intl';

const INSTAGRAM_PROFILE_URL = 'https://www.instagram.com/larutadelagarnacha/';

interface GalleryImageItem {
  src: string;
  link: string;
  alt: string;
  classes: string;
  objectPosition?: string;
}

const IMAGES: GalleryImageItem[] = [
  {
    src: '/img/2.jpg',
    link: 'https://www.instagram.com/p/Df0s1AUHQh0/?img_index=2',
    alt: 'La Ruta de la Garnacha - Publicación 2',
    classes: 'col-span-2 row-span-2',
    objectPosition: 'object-top',
  },
  {
    src: '/img/1.jpg',
    link: 'https://www.instagram.com/p/DfqZp5LDRk2/?img_index=1',
    alt: 'La Ruta de la Garnacha - Publicación 1',
    classes: 'col-span-1 row-span-1',
    objectPosition: 'object-center',
  },
  {
    src: '/img/3.jpg',
    link: 'https://www.instagram.com/p/DflQELBjavA/?img_index=2',
    alt: 'La Ruta de la Garnacha - Publicación 3',
    classes: 'col-span-1 row-span-1',
    objectPosition: 'object-top',
  },
  {
    src: '/img/4.jpg',
    link: 'https://www.instagram.com/p/DfirRxEkT26/?img_index=4',
    alt: 'La Ruta de la Garnacha - Publicación 4',
    classes: 'col-span-1 row-span-1',
    objectPosition: 'object-center',
  },
  {
    src: '/img/5.jpg',
    link: 'https://www.instagram.com/p/DfYYFiQFdfZ/?img_index=3',
    alt: 'La Ruta de la Garnacha - Publicación 5',
    classes: 'col-span-1 row-span-1',
    objectPosition: 'object-center',
  },
  {
    src: '/img/6.jpg',
    link: 'https://www.instagram.com/p/DfGWiHcjdL1/?img_index=2',
    alt: 'La Ruta de la Garnacha - Publicación 6',
    classes: 'col-span-1 row-span-1',
    objectPosition: 'object-center',
  },
];

export const GallerySection: React.FC = () => {
  const t = useTranslations('Gallery');

  return (
    <section className="py-24 bg-white text-neutral-900 relative overflow-hidden">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">

        {/* ENCABEZADO LIMPIO SIN ETIQUETA SUPERIOR */}
        <div className="text-center mb-14">
          <h2 className="text-4xl md:text-5xl font-black text-neutral-900 mb-3 uppercase tracking-tight">
            {t('title')}
          </h2>
          <p className="text-base sm:text-lg text-neutral-600 max-w-2xl mx-auto">
            {t('subtitle')}
          </p>
        </div>

        {/* COLLAGE MÁS LARGO PARA APRECIAR BIEN LAS CARAS */}
        <div className="w-full grid grid-cols-3 grid-rows-3 gap-3 sm:gap-4 h-[520px] sm:h-[720px] lg:h-[880px]">
          {IMAGES.map((item, index) => (
            <motion.a
              key={item.src}
              href={item.link}
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ duration: 0.45, delay: index * 0.08 }}
              className={`group relative block rounded-2xl overflow-hidden bg-neutral-100 shadow-sm cursor-pointer ${item.classes}`}
            >
              <Image
                src={item.src}
                alt={item.alt}
                fill
                sizes={
                  item.classes.includes('col-span-2')
                    ? '(max-width: 1280px) 66vw, 850px'
                    : '(max-width: 1280px) 33vw, 425px'
                }
                className={`object-cover ${
                  item.objectPosition ?? 'object-center'
                } group-hover:scale-105 transition-transform duration-500`}
              />
            </motion.a>
          ))}
        </div>

        {/* BOTÓN VER MÁS FOTOS -> INSTAGRAM OFICIAL */}
        <div className="mt-10 text-center relative z-20">
          <a
            href={INSTAGRAM_PROFILE_URL}
            className="inline-flex items-center gap-2 px-7 py-3.5 bg-neutral-900 hover:bg-neutral-800 text-white text-sm font-bold rounded-full shadow-md transition-all active:scale-95 cursor-pointer"
          >
            <svg
              className="w-4 h-4 fill-none stroke-current"
              viewBox="0 0 24 24"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
              aria-hidden="true"
            >
              <rect width="20" height="20" x="2" y="2" rx="5" ry="5" />
              <path d="M16 11.37A4 4 0 1 1 12.63 8 4 4 0 0 1 16 11.37z" />
              <line x1="17.5" x2="17.51" y1="6.5" y2="6.5" />
            </svg>
            <span>{t('button')}</span>
          </a>
        </div>

      </div>
    </section>
  );
};
'use client';

import React from 'react';
import Link from 'next/link';
import { useTranslations, useLocale } from 'next-intl';

export const Footer: React.FC = () => {
  const t = useTranslations('Footer');
  const locale = useLocale();

  return (
    <footer className="bg-zinc-950 text-white py-16 border-t border-zinc-900">
      <div className="max-w-7xl mx-auto px-6 grid grid-cols-1 md:grid-cols-3 gap-12 md:gap-8">
        
        {/* Columna 1: Marca y Descripción */}
        <div className="flex flex-col gap-4 md:pr-8">
          <Link href={`/${locale}`} className="flex items-center gap-2 font-black text-xl tracking-tight uppercase hover:opacity-80 transition-opacity">
            <span className="text-2xl">🌮</span>
            <span>LA RUTA DE LA GARNACHA</span>
          </Link>
          <p className="text-zinc-400 text-sm leading-relaxed max-w-sm mt-2">
            {t('description')}
          </p>
        </div>

        {/* Columna 2: Ecosistema */}
        <div className="flex flex-col gap-4">
          <h4 className="font-bold text-lg text-zinc-100 mb-2">{t('ecosystem')}</h4>
          <nav className="flex flex-col gap-3 text-zinc-400 text-sm">
            <Link href={`/${locale}/tours`} className="hover:text-orange-500 transition-colors">
              {t('tours')}
            </Link>
            <Link href={`/${locale}/tienda`} className="hover:text-orange-500 transition-colors">
              {t('store')}
            </Link>
            <Link href={`/${locale}/notas`} className="hover:text-orange-500 transition-colors">
              {t('notes')}
            </Link>
          </nav>
        </div>

        {/* Columna 3: Soporte */}
        <div className="flex flex-col gap-4">
          <h4 className="font-bold text-lg text-zinc-100 mb-2">{t('support')}</h4>
          <nav className="flex flex-col gap-3 text-zinc-400 text-sm">
            <Link href="#" className="hover:text-orange-500 transition-colors">
              {t('faq')}
            </Link>
            <Link href="#" className="hover:text-orange-500 transition-colors">
              {t('terms')}
            </Link>
            <Link href="#" className="hover:text-orange-500 transition-colors">
              {t('privacy')}
            </Link>
            <a 
              href="mailto:hola@larutadelagarnacha.mx" 
              className="hover:text-orange-500 transition-colors mt-2 text-zinc-300"
            >
              {t('contact')} hola@larutadelagarnacha.mx
            </a>
          </nav>
        </div>

      </div>
    </footer>
  );
};
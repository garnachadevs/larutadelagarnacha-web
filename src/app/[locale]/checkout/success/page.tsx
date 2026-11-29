'use client';

import React from 'react';
import { TicketQR } from '@/components/layout/TicketQR';
import { CheckCircle2, Mail } from 'lucide-react';
import { useTranslations, useLocale } from 'next-intl';

export default function CheckoutSuccessPage() {
  const t = useTranslations('CheckoutSuccess');
  const locale = useLocale();

  const mockOrder = {
    orderId: 'LRG-8472-MX',
    tourName: 'Narvarte: La meca taquera',
    clientName: 'Juan Pérez',
    date: '18 Nov 2026',
    time: '19:30 PM',
    pax: 2,
    location: 'Torikami Café',
    email: 'juan@ejemplo.com'
  };

  return (
    <main className="min-h-screen bg-zinc-100 font-sans">
      
      <section className="pt-32 pb-24 px-4 sm:px-6 lg:px-8 max-w-7xl mx-auto min-h-[80vh] flex flex-col items-center justify-center">
        
        <div className="text-center mb-10">
          <div className="w-20 h-20 bg-emerald-100 text-emerald-500 rounded-full flex items-center justify-center mx-auto mb-6 shadow-sm">
            <CheckCircle2 className="w-10 h-10" />
          </div>
          <h1 className="text-4xl md:text-5xl font-black text-zinc-900 tracking-tight mb-4">
            {t('title')}
          </h1>
          <p className="text-lg text-zinc-600 max-w-xl mx-auto flex items-center justify-center gap-2">
            <Mail className="w-5 h-5 text-orange-500" />
            {t('subtitle')} <strong className="text-zinc-900">{mockOrder.email}</strong>
          </p>
        </div>

        <div className="w-full">
          <TicketQR {...mockOrder} />
        </div>

        <div className="mt-12 flex gap-4">
          <a
            href={`/${locale}/tours`}
            className="px-6 py-3 bg-white border border-zinc-200 hover:bg-zinc-50 text-zinc-900 font-bold rounded-xl transition-colors shadow-sm text-sm"
          >
            {t('moreToursBtn')}
          </a>
          <button 
            className="px-6 py-3 bg-zinc-900 hover:bg-black text-white font-bold rounded-xl transition-colors shadow-sm text-sm" 
            onClick={() => window.print()}
          >
            {t('downloadPdfBtn')}
          </button>
        </div>

      </section>

    </main>
  );
}
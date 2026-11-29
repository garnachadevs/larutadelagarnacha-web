'use client';

import React from 'react';
import { MapPin, Calendar, Clock, Users, QrCode } from 'lucide-react';
import { useTranslations } from 'next-intl';

interface TicketProps {
  orderId: string;
  tourName: string;
  clientName: string;
  date: string;
  time: string;
  pax: number;
  location: string;
}

export const TicketQR: React.FC<TicketProps> = ({
  orderId, tourName, clientName, date, time, pax, location
}) => {
  const t = useTranslations('CheckoutSuccess');

  return (
    <div className="w-full max-w-2xl mx-auto bg-white rounded-3xl shadow-xl flex flex-col md:flex-row overflow-hidden border border-zinc-200">
      
      {/* Lado Izquierdo: Detalles del Tour */}
      <div className="flex-1 p-8 md:border-r-2 md:border-dashed md:border-zinc-200 relative bg-zinc-50">
        {/* Adornos de "recorte" de boleto en los bordes para desktop */}
        <div className="hidden md:block absolute -right-4 top-0 bottom-0 w-8 flex-col justify-between pointer-events-none">
          <div className="w-8 h-8 bg-zinc-100 rounded-full absolute -top-4 -right-4 shadow-inner" />
          <div className="w-8 h-8 bg-zinc-100 rounded-full absolute -bottom-4 -right-4 shadow-inner" />
        </div>

        <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-orange-100 text-orange-600 text-[10px] font-black uppercase tracking-wider mb-6">
          <MapPin className="w-3.5 h-3.5" />
          {t('confirmedBadge')}
        </div>

        <h3 className="text-2xl font-black text-zinc-900 leading-tight mb-2">
          {tourName}
        </h3>
        <p className="text-sm font-bold text-zinc-500 mb-8 uppercase tracking-wide">
          {t('bookedBy')} <span className="text-zinc-900">{clientName}</span>
        </p>

        <div className="grid grid-cols-2 gap-6">
          <div>
            <p className="text-[10px] uppercase font-bold text-zinc-400 mb-1">{t('dateLabel')}</p>
            <p className="text-sm font-black text-zinc-900 flex items-center gap-1.5">
              <Calendar className="w-4 h-4 text-orange-500" /> {date}
            </p>
          </div>
          <div>
            <p className="text-[10px] uppercase font-bold text-zinc-400 mb-1">{t('timeLabel')}</p>
            <p className="text-sm font-black text-zinc-900 flex items-center gap-1.5">
              <Clock className="w-4 h-4 text-orange-500" /> {time}
            </p>
          </div>
          <div>
            <p className="text-[10px] uppercase font-bold text-zinc-400 mb-1">{t('spotsLabel')}</p>
            <p className="text-sm font-black text-zinc-900 flex items-center gap-1.5">
              <Users className="w-4 h-4 text-orange-500" /> {pax} {t('spotsLabel')}
            </p>
          </div>
          <div>
            <p className="text-[10px] uppercase font-bold text-zinc-400 mb-1">{t('meetingPointLabel')}</p>
            <p className="text-sm font-black text-zinc-900 flex items-center gap-1.5">
              <MapPin className="w-4 h-4 text-orange-500" /> {location}
            </p>
          </div>
        </div>
      </div>

      {/* Lado Derecho: QR y Folio */}
      <div className="w-full md:w-64 bg-white p-8 flex flex-col items-center justify-center relative">
        <p className="text-[10px] font-bold text-zinc-400 uppercase tracking-widest mb-4 text-center">
          {t('accessCode')}
        </p>
        
        {/* Placeholder del QR (En el futuro puedes usar la librería 'qrcode.react') */}
        <div className="w-32 h-32 bg-zinc-100 rounded-xl flex items-center justify-center border-2 border-dashed border-zinc-300 mb-4 text-zinc-400">
          <QrCode className="w-16 h-16 opacity-50" />
        </div>
        
        <p className="text-xs text-zinc-500 font-medium text-center">
          {t('folio')} <strong className="text-zinc-900 font-black">{orderId}</strong>
        </p>
        <p className="text-[9px] text-zinc-400 text-center mt-4">
          {t('qrInstruction')}
        </p>
      </div>
    </div>
  );
};
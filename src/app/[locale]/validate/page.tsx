'use client';

import { Suspense } from 'react';
import { useSearchParams } from 'next/navigation';
import { useTranslations } from 'next-intl';

function ValidateContent() {
  const t = useTranslations('TicketValidation');
  const ticketId = useSearchParams().get('ticket_id');
  if (!ticketId) return <div className="p-10 text-red-500 text-center font-bold">{t('invalid')}</div>;
  return (
    <div className="min-h-screen flex flex-col items-center justify-center bg-gray-50 p-6">
      <div className="bg-white p-8 rounded-2xl shadow-xl max-w-md w-full text-center">
        <h1 className="text-2xl font-bold text-gray-800 mb-6">{t('title')}</h1>
        <p className="text-gray-500 mb-2">{t('ticketId')}</p>
        <p className="font-mono text-sm text-gray-900 bg-gray-100 p-2 rounded mb-8 break-all">{ticketId}</p>
        <p role="status" className="p-4 bg-amber-50 text-amber-900 rounded-xl font-semibold border border-amber-200">{t(ticketId.startsWith('DEMO-') ? 'demo' : 'disabled')}</p>
        <p className="mt-4 text-sm text-gray-600">{t('notice')}</p>
      </div>
    </div>
  );
}

export default function ValidateTicket() {
  const t = useTranslations('TicketValidation');
  return <Suspense fallback={<div className="min-h-screen flex items-center justify-center">{t('loading')}</div>}><ValidateContent /></Suspense>;
}

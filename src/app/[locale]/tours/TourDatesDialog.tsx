"use client";

import { useEffect, useRef, useState } from 'react';
import { X } from 'lucide-react';
import { useCartStore } from '@/store/useCartStore';
import type { CatalogTour, TourSessionStatus } from '@/types/tour.types';
import { formatTourDate, formatTourPrice } from '@/lib/tour-display';

export default function TourDatesDialog({ tour, locale, onClose }: { tour: CatalogTour; locale: string; onClose: () => void }) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const addItem = useCartStore(s => s.addItem);
  const isEn = locale === 'en';
  const [sessionId, setSessionId] = useState(tour.sessions.find(s => s.status === 'available')?.id ?? '');
  const [quantity, setQuantity] = useState(1);
  const selected = tour.sessions.find(s => s.id === sessionId && s.status === 'available');
  useEffect(() => { const dialog = dialogRef.current; if (dialog && !dialog.open) dialog.showModal(); }, []);
  const statusLabel: Record<TourSessionStatus, string> = {
    available: isEn ? 'Available' : 'Disponible',
    'sold-out': isEn ? 'Sold out' : 'Agotado',
    'not-open': isEn ? 'Sales not open' : 'Ventas aún no abiertas',
    closed: isEn ? 'Sales closed' : 'Ventas cerradas',
  };
  return (
    <dialog ref={dialogRef} onCancel={onClose} onClose={onClose} aria-labelledby="tour-dates-title"
      className="fixed inset-0 m-auto w-[calc(100%_-_2rem)] max-w-lg max-h-[90dvh] overflow-y-auto rounded-3xl bg-white p-6 sm:p-8 text-zinc-900 shadow-2xl backdrop:bg-zinc-950/60 backdrop:backdrop-blur-sm">
      <button type="button" onClick={onClose} aria-label={isEn ? 'Close' : 'Cerrar'} className="absolute top-4 right-4 rounded-full bg-zinc-100 p-2"><X className="w-5 h-5" /></button>
      <p className="text-xs font-bold uppercase tracking-widest text-orange-500">{isEn ? 'Scheduled dates' : 'Fechas programadas'}</p>
      <h2 id="tour-dates-title" className="mt-2 pr-8 text-2xl font-black">{tour.title}</h2>
      <p className="mt-2 text-xs text-zinc-500">{isEn ? 'Mexico City time' : 'Horario de Ciudad de México'}</p>
      <div className="mt-5 space-y-3">
        {tour.sessions.length === 0 && <p className="text-sm text-zinc-600">{isEn ? 'There are no scheduled dates yet.' : 'Todavía no hay fechas programadas.'}</p>}
        {tour.sessions.map(session => (
          <button key={session.id} type="button" disabled={session.status !== 'available'} aria-pressed={sessionId === session.id}
            onClick={() => { setSessionId(session.id); setQuantity(1); }}
            className={`w-full rounded-xl border p-4 text-left disabled:opacity-55 ${sessionId === session.id ? 'border-orange-500 bg-orange-50' : 'border-zinc-200'}`}>
            <span className="block font-bold">{formatTourDate(session.startsAt, locale)}</span>
            <span className="block text-sm text-zinc-600">{formatTourPrice(session.priceCents, locale)} / {isEn ? 'person' : 'persona'}</span>
            <span className="block text-xs text-zinc-600">{statusLabel[session.status]}{session.status === 'available' ? ` · ${session.available} ${isEn ? 'spots' : 'lugares'}` : ''}</span>
          </button>
        ))}
      </div>
      {selected && (
        <div className="mt-6 border-t border-zinc-200 pt-5">
          <label htmlFor="tour-preview-quantity" className="block text-sm font-bold mb-2">{isEn ? 'People' : 'Personas'}</label>
          <select id="tour-preview-quantity" value={quantity} onChange={e => setQuantity(Number(e.target.value))} className="w-full rounded-xl border border-zinc-300 bg-white p-3">
            {Array.from({ length: Math.min(selected.available, 7) }, (_, i) => <option key={i+1} value={i+1}>{i+1}</option>)}
          </select>
          <div className="mt-4 flex justify-between font-bold"><span>{isEn ? 'Estimated subtotal' : 'Subtotal estimado'}</span><span>{formatTourPrice(selected.priceCents * quantity, locale)}</span></div>
        </div>
      )}
      <p className="mt-5 rounded-xl bg-amber-50 p-3 text-xs text-amber-800">{isEn ? 'Adding to the cart does not reserve spots or process payment.' : 'Agregar al carrito no aparta lugares ni procesa pagos.'}</p>
      {selected && <button type="button" onClick={() => {
        addItem({ id: selected.id, type: 'tour', title: tour.title, price: selected.priceCents / 100,
          image: tour.image, tourDate: formatTourDate(selected.startsAt, locale) }, quantity);
        onClose();
      }} className="mt-4 w-full rounded-xl bg-orange-500 py-3 font-bold text-white">{isEn ? 'Add to cart' : 'Agregar al carrito'}</button>}
      <button type="button" onClick={onClose} className="mt-3 w-full rounded-xl bg-zinc-900 py-3 font-bold text-white">{isEn ? 'Back to routes' : 'Volver a las rutas'}</button>
    </dialog>
  );
}

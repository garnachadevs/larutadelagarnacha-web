'use client'

import { useState } from 'react'
import { createTicket } from '../../actions/tickets'
import { TicketQR } from '@/components/TicketQR';

export default function CheckoutSimulator() {
  const [loading, setLoading] = useState(false)
  
  const [generatedTicket, setGeneratedTicket] = useState<{
    id: string;
    tour_name: string;
    customer_name: string;
  } | null>(null);
  
  const [error, setError] = useState('')

  const handlePurchase = async (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    setLoading(true)
    setError('')

    const formData = new FormData(e.currentTarget)
    const result = await createTicket(formData)

    if (result.success && result.ticket) {
      setGeneratedTicket(result.ticket)
    } else {
      setError(result.message ?? 'No se pudo generar el boleto.')
    }
    
    setLoading(false)
  }

  if (generatedTicket) {
    return (
      <div className="min-h-screen flex flex-col items-center justify-center bg-gray-50 p-6">
        <h2 className="text-2xl font-bold text-green-600 mb-6">¡Reserva Confirmada!</h2>
        <TicketQR
          orderId={generatedTicket.id}
          tourName={generatedTicket.tour_name}
          clientName={generatedTicket.customer_name}
          date="Por confirmar"
          time="Por confirmar"
          pax={1}
          location="Por confirmar"
/>
        <button onClick={() => setGeneratedTicket(null)} className="mt-8 text-orange-600 underline">
          Simular otra compra
        </button>
      </div>
    )
  }

  return (
    <div className="min-h-screen flex flex-col items-center justify-center bg-gray-50 p-6">
      <div className="bg-white p-8 rounded-2xl shadow-xl max-w-md w-full">
        <h1 className="text-2xl font-bold text-gray-800 mb-6">Comprar Acceso</h1>
        <div className="mb-6 rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-800">
          Modo demostración. No se realizarán cargos ni se
          generarán reservaciones reales.
        </div>
        
        <form onSubmit={handlePurchase} className="flex flex-col gap-4">
          <div>
            <label className="block text-sm font-medium text-gray-700 mb-1">Nombre del Cliente</label>
            <input 
              type="text" 
              name="customerName" 
              required 
              className="w-full p-3 border border-gray-300 rounded-xl text-gray-900"
              placeholder="Ej. Juan Pérez"
            />
          </div>

          <div>
            <label className="block text-sm font-medium text-gray-700 mb-1">Tour de La Ruta de la Garnacha</label>
            <select name="tourName" className="w-full p-3 border border-gray-300 rounded-xl text-gray-900">
              <option value="Tour Centro Histórico">Tour Centro Histórico</option>
              <option value="Ruta Nocturna de Tacos">Ruta Nocturna de Tacos</option>
              <option value="Cata de Mezcal y Antojitos">Cata de Mezcal y Antojitos</option>
            </select>
          </div>

          {error && <p className="text-red-500 text-sm">{error}</p>}

          <button 
            type="submit" 
            disabled={loading}
            className="w-full bg-orange-600 hover:bg-orange-700 text-white font-bold py-4 rounded-xl transition-colors mt-4 disabled:opacity-50"
          >
            {loading ? 'Procesando...' : 'Pagar y Generar Boleto'}
          </button>
        </form>
      </div>
    </div>
  )
}
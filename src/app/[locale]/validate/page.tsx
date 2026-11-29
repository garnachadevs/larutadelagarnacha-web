'use client'

import { useState, Suspense } from 'react'
import { useSearchParams } from 'next/navigation'
import { redeemTicket } from '../../actions/tickets'

function ValidateContent() {
  const searchParams = useSearchParams()
  const ticketId = searchParams.get('ticket_id')
  
  const [status, setStatus] = useState<'idle' | 'loading' | 'success' | 'error'>('idle')
  const [message, setMessage] = useState('')

  if (!ticketId) {
    return <div className="p-10 text-red-500 text-center font-bold">QR Inválido o dañado.</div>
  }

  const handleValidation = async () => {
    setStatus('loading')
    const result = await redeemTicket(ticketId)
    
    if (result.success) {
      setStatus('success')
    } else {
      setStatus('error')
    }
    setMessage(result.message)
  }

  return (
    <div className="min-h-screen flex flex-col items-center justify-center bg-gray-50 p-6">
      <div className="bg-white p-8 rounded-2xl shadow-xl max-w-md w-full text-center">
        <h1 className="text-2xl font-bold text-gray-800 mb-6">Control de Acceso</h1>
        
        <p className="text-gray-500 mb-2">ID del Boleto:</p>
        <p className="font-mono text-sm text-gray-900 bg-gray-100 p-2 rounded mb-8 break-all">
          {ticketId}
        </p>

        {status === 'idle' && (
          <button 
            onClick={handleValidation}
            className="w-full bg-orange-600 hover:bg-orange-700 text-white font-bold py-4 rounded-xl transition-colors text-lg"
          >
            Validar y Dar Acceso
          </button>
        )}

        {status === 'loading' && (
          <div className="py-4 text-gray-600 font-semibold animate-pulse">
            Verificando en base de datos...
          </div>
        )}

        {status === 'success' && (
          <div className="p-4 bg-green-100 text-green-700 rounded-xl font-bold border border-green-300">
            ✅ {message}
          </div>
        )}

        {status === 'error' && (
          <div className="p-4 bg-red-100 text-red-700 rounded-xl font-bold border border-red-300">
            ❌ {message}
          </div>
        )}
      </div>
    </div>
  )
}

// Envolvemos el componente principal en Suspense para evitar errores de prerenderizado en Turbopack
export default function ValidateTicket() {
  return (
    <Suspense fallback={<div className="min-h-screen flex items-center justify-center">Cargando validador...</div>}>
      <ValidateContent />
    </Suspense>
  )
}
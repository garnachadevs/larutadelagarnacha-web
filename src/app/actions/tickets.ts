'use server'

import { createClient } from '@supabase/supabase-js'

const supabase = createClient(
  process.env.NEXT_PUBLIC_SUPABASE_URL!,
  process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!
)

export async function createTicket(formData: FormData) {
  const tourName = formData.get('tourName') as string
  const customerName = formData.get('customerName') as string

  try {
    const { data, error } = await supabase
      .from('tickets')
      .insert([{ tour_name: tourName, customer_name: customerName, status: 'activo' }])
      .select()
      .single()

    if (error) {
      return { 
        success: false, 
        message: `Error SQL: ${error.message} (Código: ${error.code})` 
      }
    }

    if (!data) {
      return { success: false, message: 'La tabla existe, pero no devolvió los datos del boleto.' }
    }

    return { success: true, ticket: data }
  } catch (err: any) {
    return { success: false, message: `Error de conexión: ${err.message}` }
  }
}

export async function redeemTicket(ticketId: string) {
  try {
    const { data, error } = await supabase
      .from('tickets')
      .update({ status: 'usado' })
      .eq('id', ticketId)
      .eq('status', 'activo')
      .select()
      .single()

    if (error || !data) {
      const check = await supabase.from('tickets').select('status').eq('id', ticketId).single()
      if (check.data?.status === 'usado') {
        return { success: false, message: '¡Cuidado! Este boleto YA FUE USADO.' }
      }
      return { success: false, message: 'Boleto no encontrado o inválido.' }
    }

    return { 
      success: true, 
      message: 'Boleto validado correctamente. Acceso permitido.', 
      ticket: data 
    }
  } catch (err) {
    return { success: false, message: 'Error de conexión con el servidor.' }
  }
}
'use server';

// import { createClient } from '@/utils/supabase/server';
// import { Resend } from 'resend';

// const resend = new Resend(process.env.RESEND_API_KEY);

interface CheckoutData {
  tourId: string;
  clientName: string;
  clientEmail: string;
  pax: number;
  totalAmount: number;
}

export async function processTourBooking(data: CheckoutData) {
  try {
    // 1. Crear el folio único
    const orderId = `LRG-${Math.floor(1000 + Math.random() * 9000)}-MX`;

    // 2. Aquí guardarías en Supabase
    /*
    const supabase = createClient();
    const { data: booking, error } = await supabase
      .from('bookings')
      .insert([
        {
          order_id: orderId,
          tour_id: data.tourId,
          client_name: data.clientName,
          client_email: data.clientEmail,
          pax: data.pax,
          amount: data.totalAmount,
          status: 'confirmed'
        }
      ]);
    if (error) throw new Error('Error al guardar en base de datos');
    */

    // 3. Enviar el correo al cliente (Ejemplo con Resend)
    /*
    await resend.emails.send({
      from: 'La Ruta de la Garnacha <reservas@larutadelagarnacha.mx>',
      to: [data.clientEmail],
      subject: `¡Boleto Confirmado! Folio ${orderId}`,
      html: `
        <h1>¡Nos vemos en la calle, ${data.clientName}!</h1>
        <p>Tu reserva está confirmada. Presenta este folio al llegar:</p>
        <h2>Folio: ${orderId}</h2>
        <p>Lugares: ${data.pax}</p>
        <p>Te esperamos 15 minutos antes en Torikami Café.</p>
      `
    });
    */

    // 4. Enviar notificación al equipo interno
    /*
    await resend.emails.send({
      from: 'Sistema de Reservas <sistema@larutadelagarnacha.mx>',
      to: ['staff@larutadelagarnacha.mx'],
      subject: `NUEVA RESERVA: ${data.pax} pax - Tour ${data.tourId}`,
      html: `<p>Nueva compra de ${data.clientName} (${data.clientEmail}). Folio: ${orderId}</p>`
    });
    */

    return { 
      success: true, 
      orderId, 
      message: 'Reserva procesada exitosamente' 
    };

  } catch (error) {
    console.error('Error procesando reserva:', error);
    return { success: false, message: 'Ocurrió un error al procesar la reserva' };
  }
}

'use server';

import { isLocalTestEnvironment } from '@/lib/local-test-environment.mjs';

import { randomUUID } from 'node:crypto';

interface DemoTicket {
  id: string;
  tour_name: string;
  customer_name: string;
  status: 'demo';
}

type TicketResult =
  | {
      success: true;
      ticket: DemoTicket;
      message: string;
    }
  | {
      success: false;
      ticket?: never;
      message: string;
    };

// Generación temporal de boletos de demostración.
export async function createTicket(
  formData: FormData
): Promise<TicketResult> {

  // Bloquear la generación simulada en producción.
  if (!isLocalTestEnvironment(process.env)) {
    return {
      success: false,
      message: 'El simulador no está disponible en producción.',
    };
  }

  const tourName = formData.get('tourName');
  const customerName = formData.get('customerName');

  // Validar los datos recibidos.
  if (
    typeof tourName !== 'string' ||
    typeof customerName !== 'string' ||
    !tourName.trim() ||
    !customerName.trim() ||
    tourName.length > 150 ||
    customerName.length > 100
  ) {
    return {
      success: false,
      message: 'Los datos proporcionados no son válidos.',
    };
  }

  const ticket: DemoTicket = {
    id: `DEMO-${randomUUID()}`,
    tour_name: tourName.trim(),
    customer_name: customerName.trim(),
    status: 'demo',
  };

  return {
    success: true,
    ticket,
    message: 'Boleto de demostración generado.',
  };
}

// La validación real permanecerá deshabilitada
// hasta implementar autenticación y permisos.
export async function redeemTicket(
  ticketId: string
): Promise<{ success: boolean; message: string }> {

  if (ticketId.startsWith('DEMO-')) {
    return {
      success: false,
      message: 'Este boleto es de prueba y no permite el acceso.',
    };
  }

  return {
    success: false,
    message: 'El sistema de validación todavía no está habilitado.',
  };
}

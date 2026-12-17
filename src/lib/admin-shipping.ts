import 'server-only';
import { notFound } from 'next/navigation';
import type { requireAdminPanel } from '@/lib/admin-auth';

export const stages = ['pendiente','preparacion','enviado','entregado'] as const;
type Stage = typeof stages[number];
type Pair = { paqueteria: string | null; guia: string | null; version: number };
type Shipment = {
  pedido_id: string;
  estado_pedido: string;
  metodo: 'domicilio';
  seguimiento: (Pair & { estado: Stage }) | null;
  historial: (Pair & { estado_nuevo: Stage; fecha: string })[];
};

function validPair(row: Pair) {
  return row && Number.isSafeInteger(row.version) && row.version > 0 &&
    ((row.paqueteria === null && row.guia === null) ||
      (typeof row.paqueteria === 'string' && typeof row.guia === 'string'));
}

export async function readShipment(client: Awaited<ReturnType<typeof requireAdminPanel>>['supabase'], id: string) {
  const { data, error } = await client.rpc('obtener_envio_admin', { p_pedido: id });
  if (error?.code === '42501' || (!error && data === null)) notFound();
  const row = data as Shipment;
  if (error || !row || row.pedido_id !== id || row.metodo !== 'domicilio' ||
      typeof row.estado_pedido !== 'string' ||
      (row.seguimiento !== null && (!validPair(row.seguimiento) || !stages.includes(row.seguimiento.estado))) ||
      !Array.isArray(row.historial) || !row.historial.every(h => validPair(h) &&
        stages.includes(h.estado_nuevo) && typeof h.fecha === 'string' && Number.isFinite(Date.parse(h.fecha)))) return null;
  return row;
}

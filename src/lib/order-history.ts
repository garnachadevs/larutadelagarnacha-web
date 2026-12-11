import 'server-only';
import type { createClient } from '@/utils/supabase/server';
import type { OrderItem, ReservedOrder } from '@/types/order.types';

export type HistoryOrder = Omit<ReservedOrder, 'items' | 'delivery'> & {
  fecha_creacion: string;
  fecha_cierre: string | null;
  pedido_items: OrderItem[];
  pedido_entregas: { metodo: string; sesion_recogida_id: string | null; costo_envio_centavos: number; total_centavos: number } | null;
};

export type OrderHistory = {
  orders: HistoryOrder[];
  hasMore: boolean;
  loadError: boolean;
  serverNow: number;
};

// Call only after getUser() on the same session client. RLS independently
// restricts both the parent and nested rows to the signed-in user.
export async function readOrderHistory(
  supabase: Awaited<ReturnType<typeof createClient>>,
  userId: string,
  offset: number,
  pageSize: number,
): Promise<OrderHistory> {
  const { data, error } = await supabase.from('pedidos')
    .select('id,estado,subtotal_centavos,fecha_creacion,fecha_expiracion,fecha_cierre,pedido_entregas(metodo,sesion_recogida_id,costo_envio_centavos,total_centavos),pedido_items(id,tipo,cantidad,precio_unitario_centavos,subtotal_centavos,nombre_es,nombre_en,talla,color,fecha_inicio_tour,sesion_tour_id)')
    .eq('usuario_id', userId)
    .order('fecha_creacion', { ascending: false })
    .order('id', { ascending: false })
    .range(offset, offset + pageSize);
  const serverNow = Date.now();
  if (error || !data) return { orders: [], hasMore: false, loadError: true, serverNow };
  return { orders: (data.slice(0, pageSize) as unknown as HistoryOrder[]), hasMore: data.length > pageSize, loadError: false, serverNow };
}

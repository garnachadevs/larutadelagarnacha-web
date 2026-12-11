import 'server-only';

import type { OrderDelivery } from '@/types/shipping.types';
import { createClient } from '@/utils/supabase/server';
import type {
  OrderItem,
  ReservedOrder,
} from '@/types/order.types';

type CheckoutState = {
  userId: string | null;
  order: ReservedOrder | null;
  loadError: boolean;
};

async function readCheckoutState(): Promise<CheckoutState> {
  const supabase = await createClient();

  const { data, error } = await supabase.auth.getUser();

  if (error || !data.user) {
    return {
      userId: null,
      order: null,
      loadError: false,
    };
  }

  const userId = data.user.id;

  const result = await supabase
    .from('pedidos')
    .select('id,estado,subtotal_centavos,fecha_expiracion')
    .eq('usuario_id', userId)
    .eq('estado', 'reservado')
    .maybeSingle();

  if (result.error) {
    return {
      userId,
      order: null,
      loadError: true,
    };
  }

  if (!result.data) {
    return {
      userId,
      order: null,
      loadError: false,
    };
  }

  const lines = await supabase
    .from('pedido_items')
    .select(
      'id,tipo,cantidad,precio_unitario_centavos,subtotal_centavos,nombre_es,nombre_en,talla,color,fecha_inicio_tour,sesion_tour_id'
    )
    .eq('pedido_id', result.data.id)
    .order('id');

  if (lines.error || !lines.data?.length) {
    return {
      userId,
      order: null,
      loadError: true,
    };
  }

  const delivery = await supabase.from('pedido_entregas')
    .select('metodo,direccion,sesion_recogida_id,subtotal_mercancia_centavos,subtotal_pedido_centavos,costo_envio_centavos,total_centavos')
    .eq('pedido_id', result.data.id).maybeSingle();
  if (delivery.error) return { userId, order: null, loadError: true };
  return {
    userId,
    order: {
      ...result.data,
      items: lines.data as OrderItem[],
      delivery: delivery.data as OrderDelivery | null,
    } as ReservedOrder,
    loadError: false,
  };
}

export async function getCheckoutState(): Promise<
  CheckoutState & { serverNow: number }
> {
  const state = await readCheckoutState();

  return {
    ...state,
    serverNow: Date.now(),
  };
}
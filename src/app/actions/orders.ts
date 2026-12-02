'use server';

import { createClient } from '@/utils/supabase/server';
import { createCommerceClient } from '@/utils/supabase/commerce-client';
import type { OrderActionResult, OrderItemInput } from '@/types/order.types';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const KNOWN_ERRORS = new Set([
  'INVENTARIO_INSUFICIENTE', 'LUGARES_INSUFICIENTES', 'PRODUCTO_NO_DISPONIBLE',
  'TOUR_NO_DISPONIBLE', 'TOUR_FUERA_DE_VENTA', 'RESERVA_ACTIVA_EXISTENTE',
  'RESERVA_VENCIDA', 'CLAVE_REUTILIZADA', 'CARRITO_INVALIDO', 'ITEM_INVALIDO',
  'ITEM_DUPLICADO', 'CANTIDAD_INVALIDA', 'CANTIDAD_TOTAL_INVALIDA',
]);

function validItems(value: unknown): value is OrderItemInput[] {
  if (!Array.isArray(value) || value.length < 1 || value.length > 20) return false;
  let total = 0;
  const keys = new Set<string>();
  for (const item of value) {
    if (!item || typeof item !== 'object' || Array.isArray(item) ||
        Object.keys(item).length !== 3 ||
        (item.tipo !== 'producto' && item.tipo !== 'tour') ||
        typeof item.id !== 'string' || !UUID.test(item.id) ||
        !Number.isInteger(item.cantidad) || item.cantidad < 1 ||
        item.cantidad > (item.tipo === 'tour' ? 7 : 10)) return false;
    const key = `${item.tipo}:${item.id.toLowerCase()}`;
    if (keys.has(key)) return false;
    keys.add(key);
    total += item.cantidad;
  }
  return total <= 20;
}

export async function reserveOrder(key: unknown, items: unknown): Promise<OrderActionResult> {
  // Desarrollo únicamente: no abrir reservas comerciales antes de integrar pagos.
  if (process.env.NODE_ENV !== 'development') return { ok: false, code: 'DISABLED' };
  if (typeof key !== 'string' || !UUID.test(key) || !validItems(items)) {
    return { ok: false, code: 'CARRITO_INVALIDO' };
  }
  try {
    const session = await createClient();
    const { data, error } = await session.auth.getUser();
    if (error || !data.user) return { ok: false, code: 'AUTH_REQUIRED' };
    const admin = createCommerceClient();
    const result = await admin.rpc('crear_pedido_reservado', {
      p_usuario_id: data.user.id, // Nunca se recibe desde el navegador.
      p_clave_idempotencia: key,
      p_items: items.map(({ tipo, id, cantidad }) => ({ tipo, id, cantidad })),
    });
    if (result.error) {
      const message = result.error.message;
      return { ok: false, code: KNOWN_ERRORS.has(message) ? message : 'UNAVAILABLE' };
    }
    if (typeof result.data !== 'string' || !UUID.test(result.data)) return { ok: false, code: 'UNAVAILABLE' };
    const created = await session.from('pedidos').select('estado,fecha_expiracion')
      .eq('id', result.data).eq('usuario_id', data.user.id).maybeSingle();
    if (created.error || !created.data) return { ok: false, code: 'UNAVAILABLE' };
    if (created.data.estado !== 'reservado' || Date.parse(created.data.fecha_expiracion) <= Date.now()) {
      return { ok: false, code: 'RESERVA_VENCIDA' };
    }
    return { ok: true };
  } catch {
    return { ok: false, code: 'UNAVAILABLE' };
  }
}

export async function cancelOrder(id: unknown): Promise<OrderActionResult> {
  if (process.env.NODE_ENV !== 'development') return { ok: false, code: 'DISABLED' };
  if (typeof id !== 'string' || !UUID.test(id)) return { ok: false, code: 'CARRITO_INVALIDO' };
  try {
    const session = await createClient();
    const { data, error } = await session.auth.getUser();
    if (error || !data.user) return { ok: false, code: 'AUTH_REQUIRED' };
    // Comprobar titularidad con RLS antes de invocar el RPC privilegiado.
    const order = await session.from('pedidos').select('id,estado')
      .eq('id', id).eq('usuario_id', data.user.id).maybeSingle();
    if (order.error) return { ok: false, code: 'UNAVAILABLE' };
    if (!order.data) return { ok: false, code: 'NOT_FOUND' };
    if (order.data.estado !== 'reservado') return { ok: true };
    const admin = createCommerceClient();
    const result = await admin.rpc('liberar_pedido_reservado', { p_pedido_id: id, p_motivo: 'cancelado' });
    if (result.error) return { ok: false, code: 'UNAVAILABLE' };
    return { ok: true };
  } catch {
    return { ok: false, code: 'UNAVAILABLE' };
  }
}

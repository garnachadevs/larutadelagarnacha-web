'use server';

import { isLocalTestEnvironment } from '@/lib/local-test-environment.mjs';

import { createClient } from '@/utils/supabase/server';
import { createCommerceClient } from '@/utils/supabase/commerce-client';
import type { DeliveryInput } from '@/types/shipping.types';
import type { OrderActionResult, OrderItemInput } from '@/types/order.types';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const KNOWN_ERRORS = new Set([
  'INVENTARIO_INSUFICIENTE', 'LUGARES_INSUFICIENTES', 'PRODUCTO_NO_DISPONIBLE',
  'TOUR_NO_DISPONIBLE', 'TOUR_FUERA_DE_VENTA', 'RESERVA_ACTIVA_EXISTENTE',
  'RESERVA_VENCIDA', 'CLAVE_REUTILIZADA', 'CARRITO_INVALIDO', 'ITEM_INVALIDO',
  'ITEM_DUPLICADO', 'CANTIDAD_INVALIDA', 'CANTIDAD_TOTAL_INVALIDA',
  'DIRECCION_INVALIDA', 'DIRECCION_NO_APLICA', 'METODO_ENTREGA_INVALIDO', 'PEDIDO_LEGADO', 'CONFIG_ENVIO_INVALIDA', 'RECOGIDA_NO_DISPONIBLE',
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

function validDelivery(value: unknown, items: OrderItemInput[]): value is DeliveryInput {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const obj = value as Record<string, unknown>;
  const hasProducts = items.some(i => i.tipo === 'producto');
  if (obj.metodo === 'recogida_tour') {
    return hasProducts && Object.keys(obj).length === 3 && obj.direccion === null &&
      typeof obj.sesion_tour_id === 'string' && UUID.test(obj.sesion_tour_id) &&
      items.some(i => i.tipo === 'tour' && i.id.toLowerCase() === (obj.sesion_tour_id as string).toLowerCase());
  }
  if (Object.keys(obj).length !== 2) return false;
  if (!hasProducts) return obj.metodo === 'sin_envio' && obj.direccion === null;
  if (obj.metodo !== 'domicilio' || !obj.direccion || typeof obj.direccion !== 'object' || Array.isArray(obj.direccion)) return false;
  const addr = obj.direccion as Record<string, unknown>;
  const required = ['destinatario','telefono','codigo_postal','estado','municipio','colonia','calle','numero_exterior','pais'];
  if (required.some(k => typeof addr[k] !== 'string' || !(addr[k] as string).trim())) return false;
  return addr.pais === 'MX' && Object.entries(addr).every(([k,v]) =>
    (required.includes(k) || ['numero_interior','referencias'].includes(k)) && typeof v === 'string' && v.length <= 250);
}

export async function reserveOrder(key: unknown, items: unknown, delivery: unknown): Promise<OrderActionResult> {
  // Desarrollo únicamente: no abrir reservas comerciales antes de integrar pagos.
  if (!isLocalTestEnvironment(process.env)) return { ok: false, code: 'DISABLED' };
  if (typeof key !== 'string' || !UUID.test(key) || !validItems(items)) {
    return { ok: false, code: 'CARRITO_INVALIDO' };
  }
  if (!validDelivery(delivery, items)) return { ok: false, code: 'DIRECCION_INVALIDA' };
  try {
    const session = await createClient();
    const { data, error } = await session.auth.getUser();
    if (error || !data.user) return { ok: false, code: 'AUTH_REQUIRED' };
    const admin = createCommerceClient();
    const args = { p_usuario_id: data.user.id, p_clave_idempotencia: key,
      p_items: items.map(({ tipo, id, cantidad }) => ({ tipo, id, cantidad })) };
    const result = delivery.metodo === 'recogida_tour'
      ? await admin.rpc('crear_pedido_con_recogida', { ...args, p_sesion_id: delivery.sesion_tour_id })
      : await admin.rpc('crear_pedido_con_entrega', { ...args, p_metodo: delivery.metodo, p_direccion: delivery.direccion });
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
  if (!isLocalTestEnvironment(process.env)) return { ok: false, code: 'DISABLED' };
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

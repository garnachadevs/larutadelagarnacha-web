import {
  DELIVERY_METHODS,
  ORDER_UUID_PATTERN,
  isOrderSummary,
  type DeliveryMethod,
  type OrderSummary,
} from './admin-order-list';

const UUID = new RegExp(`^${ORDER_UUID_PATTERN}$`);

export interface OrderLine {
  id: string;
  tipo: 'producto' | 'tour';
  nombre_es: string;
  nombre_en: string | null;
  sku: string | null;
  talla: string | null;
  color: string | null;
  cantidad: number;
  precio_unitario_centavos: number;
  subtotal_centavos: number | null;
  fecha_inicio_tour: string | null;
  fecha_fin_tour: string | null;
  recogida_en_esta_sesion: boolean;
}

export interface OrderDelivery {
  metodo: Exclude<DeliveryMethod, 'sin_registro'>;
  subtotal_mercancia_centavos: number;
  subtotal_pedido_centavos: number;
  tarifa_aplicada_centavos: number;
  umbral_aplicado_centavos: number;
  envio_gratis_habilitado: boolean;
  costo_envio_centavos: number;
  total_centavos: number | null;
  fecha_creacion: string;
}

export interface OrderDetail {
  pedido: OrderSummary;
  partidas: OrderLine[];
  entrega: OrderDelivery | null;
  subtotal_partidas_centavos: number | null;
  subtotal_coincide: boolean | null;
}

export function isOrderUuid(value: unknown): value is string {
  return typeof value === 'string' && value.length === 36 && UUID.test(value);
}

function record(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function count(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0;
}

function date(value: unknown): value is string {
  return typeof value === 'string' && Number.isFinite(Date.parse(value));
}

function nullableText(value: unknown): value is string | null {
  return value === null || typeof value === 'string';
}

function line(value: unknown): value is OrderLine {
  if (!record(value)
      || !isOrderUuid(value.id)
      || typeof value.nombre_es !== 'string'
      || !nullableText(value.nombre_en)
      || !count(value.cantidad) || value.cantidad < 1
      || !count(value.precio_unitario_centavos) || value.precio_unitario_centavos < 1
      || !(value.subtotal_centavos === null || count(value.subtotal_centavos))
      || typeof value.recogida_en_esta_sesion !== 'boolean') return false;

  if (value.tipo === 'producto') {
    return typeof value.sku === 'string'
      && typeof value.talla === 'string'
      && typeof value.color === 'string'
      && value.fecha_inicio_tour === null
      && value.fecha_fin_tour === null
      && !value.recogida_en_esta_sesion;
  }
  return value.tipo === 'tour'
    && value.sku === null
    && value.talla === null
    && value.color === null
    && date(value.fecha_inicio_tour)
    && date(value.fecha_fin_tour)
    && Date.parse(value.fecha_fin_tour) > Date.parse(value.fecha_inicio_tour);
}

function delivery(value: unknown): value is OrderDelivery {
  return record(value)
    && DELIVERY_METHODS.some(method => method !== 'sin_registro' && method === value.metodo)
    && count(value.subtotal_mercancia_centavos)
    && count(value.subtotal_pedido_centavos)
    && count(value.tarifa_aplicada_centavos)
    && count(value.umbral_aplicado_centavos)
    && typeof value.envio_gratis_habilitado === 'boolean'
    && count(value.costo_envio_centavos)
    && (value.total_centavos === null || count(value.total_centavos))
    && date(value.fecha_creacion);
}

// Validar contrato e identidad, sin corregir diferencias historicas.
export function readOrderDetail(value: unknown, requestedId: string): OrderDetail | null {
  if (!isOrderUuid(requestedId)
      || !record(value)
      || !isOrderSummary(value.pedido)
      || value.pedido.id.toLowerCase() !== requestedId.toLowerCase()
      || !Array.isArray(value.partidas)
      || !value.partidas.every(line)
      || value.partidas.length !== value.pedido.lineas
      || !(value.entrega === null || delivery(value.entrega))
      || !(value.subtotal_partidas_centavos === null || count(value.subtotal_partidas_centavos))
      || !(value.subtotal_coincide === null || typeof value.subtotal_coincide === 'boolean')) {
    return null;
  }
  const pedido = value.pedido;
  const partidas: OrderLine[] = value.partidas;
  const entrega = value.entrega;
  if (new Set(partidas.map(item => item.id.toLowerCase())).size !== partidas.length) return null;
  if (entrega === null) {
    if (pedido.metodo_entrega !== 'sin_registro') return null;
  } else if (entrega.metodo !== pedido.metodo_entrega
      || entrega.costo_envio_centavos !== pedido.costo_envio_centavos
      || entrega.total_centavos !== pedido.total_centavos) {
    return null;
  }
  const units = partidas.filter(item => item.tipo === 'producto').reduce((n, item) => n + item.cantidad, 0);
  const places = partidas.filter(item => item.tipo === 'tour').reduce((n, item) => n + item.cantidad, 0);
  if (units !== pedido.unidades_producto || places !== pedido.lugares_tour) return null;
  const expectedType = units > 0 && places > 0 ? 'mixto'
    : units > 0 ? 'producto' : places > 0 ? 'tour' : 'sin_items';
  if (pedido.tipo !== expectedType) return null;
  const complete = partidas.length > 0 && partidas.every(item => item.subtotal_centavos !== null);
  const sum = complete ? partidas.reduce((n, item) => n + (item.subtotal_centavos ?? 0), 0) : null;
  if ((sum !== null && !Number.isSafeInteger(sum))
      || sum !== value.subtotal_partidas_centavos
      || (sum === null ? null : sum === pedido.subtotal_centavos) !== value.subtotal_coincide) return null;

  // La diferencia registrada no es un error de transporte: se presenta al admin.
  return {
    pedido,
    partidas,
    entrega,
    subtotal_partidas_centavos: value.subtotal_partidas_centavos,
    subtotal_coincide: value.subtotal_coincide,
  };
}

export const ORDER_PAGE_SIZE = 25;
export const ORDER_MAX_PAGE = Math.floor(1000000 / ORDER_PAGE_SIZE) + 1;
export const ORDER_STATES = ['reservado', 'cancelado', 'expirado', 'confirmado_prueba'] as const;
export const ORDER_TYPES = ['producto', 'tour', 'mixto', 'sin_items'] as const;
export const DELIVERY_METHODS = ['domicilio', 'sin_envio', 'recogida_tour', 'sin_registro'] as const;
export const ORDER_UUID_PATTERN = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}';
const UUID = new RegExp(`^${ORDER_UUID_PATTERN}$`);

export type OrderState = typeof ORDER_STATES[number];
export type OrderType = typeof ORDER_TYPES[number];
export type DeliveryMethod = typeof DELIVERY_METHODS[number];
export type OrderSearchParams = Record<string, string | string[] | undefined>;

export interface OrderFilters {
  page: number;
  estado: OrderState | null;
  tipo: OrderType | null;
  metodo: DeliveryMethod | null;
  pedidoId: string | null;
}

export interface OrderSummary {
  id: string;
  estado: OrderState;
  moneda: 'MXN';
  fecha_creacion: string;
  fecha_expiracion: string;
  fecha_cierre: string | null;
  reserva_vencida_sin_liberar: boolean;
  tipo: OrderType;
  lineas: number;
  unidades_producto: number;
  lugares_tour: number;
  metodo_entrega: DeliveryMethod;
  subtotal_centavos: number;
  costo_envio_centavos: number | null;
  total_centavos: number | null;
}

export interface OrderListResult {
  total: number;
  limite: number;
  desplazamiento: number;
  pedidos: OrderSummary[];
}

function choice<T extends string>(
  raw: string | string[] | undefined,
  values: readonly T[],
): T | null | undefined {
  if (raw === undefined || raw === '') return null;
  if (typeof raw !== 'string') return undefined;
  return values.find(value => value === raw);
}

// Si la URL es invalida, no ampliar silenciosamente el ambito de consulta.
export function parseOrderFilters(query: OrderSearchParams): {
  valid: boolean;
  filters: OrderFilters;
  idInput: string;
} {
  const state = choice(query.estado, ORDER_STATES);
  const type = choice(query.tipo, ORDER_TYPES);
  const method = choice(query.entrega, DELIVERY_METHODS);
  const rawId = typeof query.id === 'string' ? query.id.trim() : '';
  const idValid = query.id === undefined ||
    (typeof query.id === 'string' && (rawId === '' || UUID.test(rawId)));
  const rawPage = query.page;
  const page = rawPage === undefined
    ? 1
    : typeof rawPage === 'string' && /^[1-9][0-9]{0,4}$/.test(rawPage)
      ? Number(rawPage)
      : 0;
  const pageValid = Number.isSafeInteger(page) && page >= 1 && page <= ORDER_MAX_PAGE;
  return {
    valid: state !== undefined && type !== undefined && method !== undefined && idValid && pageValid,
    filters: {
      page: pageValid ? page : 1,
      estado: state ?? null,
      tipo: type ?? null,
      metodo: method ?? null,
      pedidoId: idValid && rawId ? rawId.toLowerCase() : null,
    },
    idInput: rawId.slice(0, 80),
  };
}

export function orderListHref(base: string, filters: OrderFilters, page: number): string {
  const params = new URLSearchParams();
  if (filters.estado !== null) params.set('estado', filters.estado);
  if (filters.tipo !== null) params.set('tipo', filters.tipo);
  if (filters.metodo !== null) params.set('entrega', filters.metodo);
  if (filters.pedidoId !== null) params.set('id', filters.pedidoId);
  if (page > 1) params.set('page', String(page));
  const query = params.toString();
  return query ? `${base}?${query}` : base;
}

function record(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function count(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0;
}

function isoDate(value: unknown): value is string {
  return typeof value === 'string' && Number.isFinite(Date.parse(value));
}

function member<T extends string>(value: unknown, options: readonly T[]): value is T {
  return typeof value === 'string' && options.some(option => option === value);
}

export function isOrderSummary(value: unknown): value is OrderSummary {
  if (!record(value)) return false;
  return typeof value.id === 'string' && UUID.test(value.id)
    && member(value.estado, ORDER_STATES)
    && value.moneda === 'MXN'
    && isoDate(value.fecha_creacion)
    && isoDate(value.fecha_expiracion)
    && (value.fecha_cierre === null || isoDate(value.fecha_cierre))
    && typeof value.reserva_vencida_sin_liberar === 'boolean'
    && member(value.tipo, ORDER_TYPES)
    && count(value.lineas)
    && count(value.unidades_producto)
    && count(value.lugares_tour)
    && member(value.metodo_entrega, DELIVERY_METHODS)
    && count(value.subtotal_centavos)
    && (value.costo_envio_centavos === null || count(value.costo_envio_centavos))
    && (value.total_centavos === null || count(value.total_centavos))
    && (value.metodo_entrega !== 'sin_registro' ||
        (value.costo_envio_centavos === null && value.total_centavos === null));
}

// No presentar una respuesta incorrecta como si fuera un listado vacio.
export function readOrderList(value: unknown, page: number): OrderListResult | null {
  const offset = (page - 1) * ORDER_PAGE_SIZE;
  if (!record(value)
      || !count(value.total)
      || value.limite !== ORDER_PAGE_SIZE
      || value.desplazamiento !== offset
      || !Array.isArray(value.pedidos)
      || value.pedidos.length !== Math.min(ORDER_PAGE_SIZE, Math.max(0, value.total - offset))
      || !value.pedidos.every(isOrderSummary)) {
    return null;
  }
  if (new Set(value.pedidos.map(item => item.id.toLowerCase())).size !== value.pedidos.length) {
    return null;
  }
  return {
    total: value.total,
    limite: ORDER_PAGE_SIZE,
    desplazamiento: offset,
    pedidos: value.pedidos,
  };
}

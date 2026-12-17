import { ORDER_STATES, ORDER_UUID_PATTERN, type OrderState } from './admin-order-list';

export const PAYMENT_PAGE_SIZE = 25;
export const PAYMENT_MAX_PAGE = Math.floor(1000000 / PAYMENT_PAGE_SIZE) + 1;
export const PREFERENCES = ['creando', 'lista', 'incierta', 'fallida'] as const;
export const APPLICATIONS = ['sin_observaciones', 'sin_aplicar', 'aplicado_prueba'] as const;
export const EVIDENCE_STATES = ['ausente', 'registrada', 'invalidada'] as const;
export const KNOWN_PROVIDER_STATES = ['approved', 'pending', 'in_process', 'rejected', 'cancelled', 'refunded', 'charged_back', 'authorized', 'in_mediation'] as const;
export const PROVIDER_STATE_PATTERN = '[a-z_]{1,60}';
const UUID = new RegExp(`^${ORDER_UUID_PATTERN}$`);
const PROVIDER_STATE = new RegExp(`^${PROVIDER_STATE_PATTERN}$`);

type Preference = typeof PREFERENCES[number];
type Application = typeof APPLICATIONS[number];
type EvidenceState = typeof EVIDENCE_STATES[number];
export type PaymentSearchParams = Record<string, string | string[] | undefined>;
export interface PaymentFilters {
  page: number;
  preference: Preference | null;
  application: Application | null;
  provider: string | null;
  orderId: string | null;
}

export interface PaymentObservation {
  id: string;
  estado_proveedor: string;
  estado_aplicacion: Exclude<Application, 'sin_observaciones'>;
  monto_observado_centavos: number;
  moneda_observada: string;
  live_mode_proveedor: boolean | null;
  fecha_actualizacion_proveedor: string;
  fecha_aprobacion_proveedor: string | null;
  fecha_primera_observacion: string;
  fecha_ultima_observacion: string;
  monto_coincide: boolean;
  moneda_coincide: boolean;
  cuenta_coincide: boolean;
  referencia_coincide: boolean | null;
  evidencia_version: EvidenceState;
  conflicto_version: boolean;
  evidencia_anterior: boolean;
  conflicto_anterior: boolean;
}
export interface PaymentRecord {
  intento_id: string;
  pedido_id: string;
  estado_pedido: OrderState;
  proveedor: 'mercadopago';
  modo: 'prueba';
  estado_preferencia: Preference;
  monto_esperado_centavos: number;
  moneda_esperada: 'MXN';
  fecha_creacion_intento: string;
  fecha_actualizacion_intento: string;
  pago: PaymentObservation | null;
}
export interface PaymentListResult {
  total: number;
  limite: number;
  desplazamiento: number;
  registros: PaymentRecord[];
}

function member<T extends string>(value: unknown, options: readonly T[]): value is T {
  return typeof value === 'string' && options.some(option => option === value);
}
function choice<T extends string>(value: unknown, options: readonly T[]): T | null | undefined {
  if (value === undefined || value === '') return null;
  return options.find(option => option === value);
}
function uuid(value: unknown): value is string {
  return typeof value === 'string' && value.length === 36 && UUID.test(value);
}
function providerState(value: unknown): value is string {
  return typeof value === 'string' && value.length >= 1 && value.length <= 60
    && !/[^a-z_]/.test(value) && PROVIDER_STATE.test(value);
}
export function parsePaymentFilters(query: PaymentSearchParams) {
  const preference = choice(query.preferencia, PREFERENCES);
  const application = choice(query.aplicacion, APPLICATIONS);
  const rawProvider = typeof query.proveedor === 'string' ? query.proveedor.trim() : '';
  const validProvider = query.proveedor === undefined ||
    (typeof query.proveedor === 'string' && (rawProvider === '' || providerState(rawProvider)));
  const rawId = typeof query.id === 'string' ? query.id.trim() : '';
  const validId = query.id === undefined ||
    (typeof query.id === 'string' && (rawId === '' || uuid(rawId)));
  const rawPage = query.page;
  const page = rawPage === undefined ? 1
    : typeof rawPage === 'string' && /^[1-9][0-9]{0,4}$/.test(rawPage) ? Number(rawPage) : 0;
  const validPage = Number.isSafeInteger(page) && page >= 1 && page <= PAYMENT_MAX_PAGE;
  const filters: PaymentFilters = {
    page: validPage ? page : 1,
    preference: preference ?? null,
    application: application ?? null,
    provider: validProvider && rawProvider ? rawProvider : null,
    orderId: validId && rawId ? rawId.toLowerCase() : null,
  };
  return {
    valid: preference !== undefined && application !== undefined && validProvider && validId && validPage,
    filters,
    idInput: rawId.slice(0, 80),
    providerInput: rawProvider.slice(0, 80),
  };
}

export function paymentListHref(base: string, filters: PaymentFilters, page: number): string {
  const params = new URLSearchParams();
  if (filters.preference !== null) params.set('preferencia', filters.preference);
  if (filters.application !== null) params.set('aplicacion', filters.application);
  if (filters.provider !== null) params.set('proveedor', filters.provider);
  if (filters.orderId !== null) params.set('id', filters.orderId);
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
function date(value: unknown): value is string {
  return typeof value === 'string' && Number.isFinite(Date.parse(value));
}
function nullableBoolean(value: unknown): value is boolean | null {
  return value === null || typeof value === 'boolean';
}
function observation(value: unknown): value is PaymentObservation {
  return record(value)
    && uuid(value.id)
    && providerState(value.estado_proveedor)
    && member(value.estado_aplicacion, ['sin_aplicar', 'aplicado_prueba'] as const)
    && count(value.monto_observado_centavos)
    && typeof value.moneda_observada === 'string' && /^[A-Z]{3}$/.test(value.moneda_observada) && value.moneda_observada.length === 3
    && nullableBoolean(value.live_mode_proveedor)
    && date(value.fecha_actualizacion_proveedor)
    && (value.fecha_aprobacion_proveedor === null || date(value.fecha_aprobacion_proveedor))
    && date(value.fecha_primera_observacion)
    && date(value.fecha_ultima_observacion)
    && typeof value.monto_coincide === 'boolean'
    && typeof value.moneda_coincide === 'boolean'
    && typeof value.cuenta_coincide === 'boolean'
    && nullableBoolean(value.referencia_coincide)
    && member(value.evidencia_version, EVIDENCE_STATES)
    && typeof value.conflicto_version === 'boolean'
    && typeof value.evidencia_anterior === 'boolean'
    && typeof value.conflicto_anterior === 'boolean';
}
function payment(value: unknown): value is PaymentRecord {
  if (!record(value) || !uuid(value.intento_id) || !uuid(value.pedido_id)
    || !member(value.estado_pedido, ORDER_STATES)
    || value.proveedor !== 'mercadopago' || value.modo !== 'prueba'
    || !member(value.estado_preferencia, PREFERENCES)
    || !count(value.monto_esperado_centavos) || value.monto_esperado_centavos < 1
    || value.moneda_esperada !== 'MXN'
    || !date(value.fecha_creacion_intento) || !date(value.fecha_actualizacion_intento)) return false;
  if (value.pago === null) return true;
  return observation(value.pago)
    && value.pago.monto_coincide === (value.pago.monto_observado_centavos === value.monto_esperado_centavos)
    && value.pago.moneda_coincide === (value.pago.moneda_observada === value.moneda_esperada);
}

export function readPaymentList(value: unknown, filters: PaymentFilters): PaymentListResult | null {
  const offset = (filters.page - 1) * PAYMENT_PAGE_SIZE;
  if (!record(value) || !count(value.total) || value.limite !== PAYMENT_PAGE_SIZE
    || value.desplazamiento !== offset || !Array.isArray(value.registros)
    || value.registros.length !== Math.min(PAYMENT_PAGE_SIZE, Math.max(0, value.total - offset))
    || !value.registros.every(payment)) return null;
  const ids = new Set<string>();
  const seenAttempts = new Map<string, boolean>();
  for (const row of value.registros) {
    const paymentId = row.pago ? row.pago.id.toLowerCase() : 'none:' + row.intento_id.toLowerCase();
    const attemptId = row.intento_id.toLowerCase();
    const hasPayment = row.pago !== null;
    if (ids.has(paymentId) || (seenAttempts.has(attemptId) && seenAttempts.get(attemptId) !== hasPayment)
      || (filters.preference !== null && row.estado_preferencia !== filters.preference)
      || (filters.application !== null && (row.pago?.estado_aplicacion ?? 'sin_observaciones') !== filters.application)
      || (filters.provider !== null && row.pago?.estado_proveedor !== filters.provider)
      || (filters.orderId !== null && row.pedido_id.toLowerCase() !== filters.orderId)) return null;
    ids.add(paymentId);
    seenAttempts.set(attemptId, hasPayment);
  }
  return {
    total: value.total, limite: PAYMENT_PAGE_SIZE, desplazamiento: offset, registros: value.registros,
  };
}

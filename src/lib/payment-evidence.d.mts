export function providerId(value: unknown): string;
export function amount(value: unknown): number;
export function timestamp(value: unknown): string;
export function verifyTestSeller(me: unknown, seller: string): void;
export type Observation = {
  p_referencia: string; p_id_pago: string; p_cuenta: string; p_monto: number; p_moneda: string;
  p_estado: string; p_detalle: string | null; p_live_mode: boolean | null; p_actualizado: string; p_aprobado: string | null;
  p_vendedor_verificado: string; p_comprador_observado: string | null; p_origen: 'consulta' | 'webhook' | 'conciliacion';
};
export function observationArgs(detail: unknown, id: string, reference: string, seller: string, origin: Observation['p_origen']): Observation;
export function observationMatches(saved: Record<string, unknown>, args: Observation, seller: string, buyer: string, expected: number): boolean;

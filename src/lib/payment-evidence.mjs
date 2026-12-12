// Adaptador puro compartido. Solo recibe datos consultados por el servidor.
// No importa credenciales ni ejecuta llamadas externas.
const ID = /^\d{1,30}$/;
export function providerId(value) {
  if ((typeof value !== 'string' && typeof value !== 'number') ||
      (typeof value === 'number' && !Number.isSafeInteger(value)) || !ID.test(String(value))) throw new Error('MP_RESPONSE');
  return String(value);
}
export function amount(value) {
  if (typeof value === 'string' && /^\d+(?:\.\d{1,2})?$/.test(value)) value = Number(value);
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) throw new Error('MP_RESPONSE');
  const cents = Math.round(value * 100);
  if (!Number.isSafeInteger(cents) || Math.abs(value - cents / 100) > 1e-8) throw new Error('MP_RESPONSE');
  return cents;
}
export function timestamp(value) {
  if (typeof value !== 'string' || !Number.isFinite(Date.parse(value)) || !/(?:Z|[+-]\d{2}:?\d{2})$/i.test(value)) throw new Error('MP_RESPONSE');
  return value;
}
export function verifyTestSeller(me, seller) {
  if (!me || typeof me !== 'object' || String(me.id) !== seller || me.country_id !== 'MX' || !Array.isArray(me.tags) || !me.tags.includes('test_user')) throw new Error('MP_SELLER_NOT_TEST');
}
export function observationArgs(detail, id, reference, seller, origin) {
  if (!detail || typeof detail !== 'object' || Array.isArray(detail) || providerId(detail.id) !== id || detail.external_reference !== reference ||
      typeof detail.currency_id !== 'string' || !/^[A-Z]{3}$/.test(detail.currency_id) ||
      typeof detail.status !== 'string' || !/^[a-z_]{1,60}$/.test(detail.status) ||
      (detail.status_detail != null && (typeof detail.status_detail !== 'string' || detail.status_detail.length > 120)) ||
      (detail.live_mode != null && typeof detail.live_mode !== 'boolean') || !ID.test(seller) || !['consulta','webhook','conciliacion'].includes(origin)) throw new Error('MP_RESPONSE');
  let payer = null;
  try { payer = providerId(detail.payer?.id); } catch { /* No afirmar identidad desconocida. */ }
  return { p_referencia: reference, p_id_pago: id, p_cuenta: providerId(detail.collector_id), p_monto: amount(detail.transaction_amount),
    p_moneda: detail.currency_id, p_estado: detail.status, p_detalle: detail.status_detail ?? null, p_live_mode: detail.live_mode ?? null,
    p_actualizado: timestamp(detail.date_last_updated), p_aprobado: detail.date_approved == null ? null : timestamp(detail.date_approved),
    p_vendedor_verificado: seller, p_comprador_observado: payer, p_origen: origin };
}
export function observationMatches(saved, args, seller, buyer, expected) {
  // Un pago aplicado sigue siendo observable; una devolucion o cambio posterior
  // requiere revision, no una nueva confirmacion ni restitucion de inventario.
  const applicationOk = saved.estado_aplicacion === 'sin_aplicar' ||
    (saved.estado_aplicacion === 'aplicado_prueba' && args.p_estado === 'approved' && args.p_detalle === 'accredited');
  return applicationOk && ['nuevo','actualizado','duplicado'].includes(saved.resultado) &&
    saved.importe_coincide === true && saved.moneda_coincide === true && saved.cuenta_coincide === true &&
    args.p_monto === expected && args.p_moneda === 'MXN' && args.p_cuenta === seller && args.p_comprador_observado === buyer &&
    typeof args.p_live_mode === 'boolean' && (args.p_estado === 'approved' ? saved.evidencia === 'registrada' : saved.evidencia === 'revision');
}

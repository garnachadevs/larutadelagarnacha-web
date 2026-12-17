'use server';

import { revalidatePath } from 'next/cache';
import { notFound } from 'next/navigation';
import { requireAdminPanel } from '@/lib/admin-auth';
import { isOrderUuid } from '@/lib/admin-order-detail';
import { readShipment, stages } from '@/lib/admin-shipping';

type Result = 'invalid' | 'stale' | 'busy' | 'failed' | null;

function field(form: FormData, name: string, limit: number) {
  const values = form.getAll(name);
  const value = values[0];
  if (values.length !== 1 || typeof value !== 'string' || value.length > limit ||
      Array.from(value).some(c => c.charCodeAt(0) < 32 || c.charCodeAt(0) === 127)) return undefined;
  return value.trim();
}

export async function saveShipment(locale: string, id: string, version: number, previous: Result, form: FormData): Promise<Result> {
  void previous;
  const { supabase } = await requireAdminPanel(locale);
  if (!isOrderUuid(id) || !['es','en'].includes(locale) || !Number.isSafeInteger(version) || version < 0) return 'invalid';
  const carrier = field(form,'carrier',100);
  const guide = field(form,'guide',120);
  const stage = stages.find(s => s === form.get('stage'));
  if (!stage || carrier === undefined || guide === undefined || Boolean(carrier) !== Boolean(guide) ||
      (!guide && (stage === 'enviado' || stage === 'entregado'))) return 'invalid';
  const row = await readShipment(supabase,id);
  if (!row) return 'failed';
  const current = row.seguimiento;
  if ((current?.version ?? 0) !== version) return 'stale';
  const before = current?.estado ?? 'pendiente';
  if (row.estado_pedido !== 'confirmado_prueba' || before === 'entregado' ||
      (stage !== before && stage !== stages[stages.indexOf(before)+1])) return 'invalid';
  if (stage === 'entregado' && (form.get('confirm') !== 'yes' ||
      carrier !== current?.paqueteria || guide !== current?.guia)) return 'invalid';
  const {error} = await supabase.rpc('guardar_envio_admin',{
    p_pedido:id, p_estado:stage, p_paqueteria:carrier || null, p_guia:guide || null, p_version:version,
  });
  if (error) {
    if (error.code === '42501') notFound();
    if (error.code === '40001') return 'stale';
    if (error.code === '55P03') return 'busy';
    return ['22023','23514'].includes(error.code) ? 'invalid' : 'failed';
  }
  revalidatePath(`/${locale}/admin/envios/${id}`);
  return null;
}

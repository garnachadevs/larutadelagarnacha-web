import 'server-only';
import { createCatalogClient } from '@/utils/supabase/catalog-client';

// Solo para mostrar opciones. El RPC valida nuevamente la sesion bajo bloqueo.
export async function getPickupSessionIds(): Promise<string[]> {
  try {
    const db = createCatalogClient();
    const now = Date.now();
    const { data, error } = await db.from('sesiones_tour').select('id')
      .eq('entrega_merch_habilitada', true).eq('estado', 'programada')
      .eq('ventas_suspendidas', false)
      .gt('fecha_inicio', new Date(now).toISOString())
      .lte('ventas_desde', new Date(now).toISOString())
      .gte('ventas_hasta', new Date(now + 600000).toISOString())
      .gt('disponibles', 0).order('fecha_inicio');
    return error || !data ? [] : data.map(row => row.id);
  } catch { return []; }
}

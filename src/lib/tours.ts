import 'server-only';

import { createCatalogClient } from '@/utils/supabase/catalog-client';
import type { CatalogTour, CatalogTourSession, TourSessionStatus } from '@/types/tour.types';

interface TourRow {
  id: string; slug: string; nombre_es: string; nombre_en: string | null;
  descripcion_es: string | null; descripcion_en: string | null;
  zona: string; imagen_url: string | null;
}
interface SessionRow {
  id: string; tour_id: string; fecha_inicio: string; fecha_fin: string;
  ventas_desde: string; ventas_hasta: string; precio_centavos: number;
  disponibles: number; entrega_merch_habilitada: boolean; ventas_suspendidas: boolean;
}

const ORDER = ['centro-historico', 'tepito', 'coyoacan', 'merced-jamaica', 'narvarte', 'ultimate-taco'];
const orderOf = (slug: string) => { const i = ORDER.indexOf(slug); return i < 0 ? ORDER.length : i; };

function sessionStatus(row: SessionRow, now: number): TourSessionStatus {
  if (Date.parse(row.ventas_hasta) <= now) return 'closed';
  if (row.ventas_suspendidas !== false) return 'suspended';
  if (Date.parse(row.ventas_desde) > now) return 'not-open';
  return row.disponibles > 0 ? 'available' : 'sold-out';
}

export async function getTours(locale: string): Promise<CatalogTour[]> {
  const supabase = createCatalogClient();
  const now = Date.now();
  const [toursResult, sessionsResult] = await Promise.all([
    supabase.from('tours').select('id,slug,nombre_es,nombre_en,descripcion_es,descripcion_en,zona,imagen_url').eq('estado','publicado').order('slug'),
    supabase.from('sesiones_tour').select('id,tour_id,fecha_inicio,fecha_fin,ventas_desde,ventas_hasta,precio_centavos,disponibles,entrega_merch_habilitada,ventas_suspendidas').eq('estado','programada').gt('fecha_inicio',new Date(now).toISOString()).order('fecha_inicio').order('id'),
  ]);
  if (toursResult.error || sessionsResult.error) {
    console.error('[Tours] Error de catalogo', { tours: toursResult.error?.code, sessions: sessionsResult.error?.code });
    throw new Error('No fue posible consultar el catalogo de tours.');
  }
  const byTour = new Map<string, CatalogTourSession[]>();
  for (const row of (sessionsResult.data ?? []) as SessionRow[]) {
    const session: CatalogTourSession = {
      id: row.id, startsAt: row.fecha_inicio, endsAt: row.fecha_fin,
      priceCents: row.precio_centavos, available: row.disponibles,
      status: sessionStatus(row, now), merchDeliveryEnabled: row.entrega_merch_habilitada,
    };
    const list = byTour.get(row.tour_id) ?? [];
    list.push(session); byTour.set(row.tour_id, list);
  }
  const isEn = locale === 'en';
  return ((toursResult.data ?? []) as TourRow[]).map((row): CatalogTour => {
    const sessions = byTour.get(row.id) ?? [];
    const available = sessions.filter(s => s.status === 'available');
    const next = available[0] ?? sessions[0];
    return {
      id: row.id, slug: row.slug, title: (isEn ? row.nombre_en : row.nombre_es) || row.nombre_es,
      titleEs: row.nombre_es, titleEn: row.nombre_en || row.nombre_es,
      description: (isEn ? row.descripcion_en : row.descripcion_es) || row.descripcion_es || '',
      zone: row.zona, image: row.imagen_url || '/brand/product-placeholder.svg', sessions,
      priceCents: available.length ? Math.min(...available.map(s => s.priceCents)) : null,
      durationMinutes: next ? Math.round((Date.parse(next.endsAt)-Date.parse(next.startsAt))/60000) : null,
    };
  }).sort((a,b) => orderOf(a.slug)-orderOf(b.slug) || a.slug.localeCompare(b.slug));
}

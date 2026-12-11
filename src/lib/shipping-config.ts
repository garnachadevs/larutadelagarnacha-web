import 'server-only';
import { cache } from 'react';
import { createCommerceClient } from '@/utils/supabase/commerce-client';
import type { ShippingRule } from '@/types/shipping.types';

// No cache persistente; solamente deduplica lecturas en un render del servidor.
export const getShippingRule = cache(async (): Promise<ShippingRule | null> => {
  try {
    const db = createCommerceClient();
    const { data, error } = await db.from('configuracion_envios')
      .select('tarifa_centavos,umbral_gratis_centavos,envio_gratis_habilitado').eq('id', 1).maybeSingle();
    if (error || !data || !Number.isSafeInteger(data.tarifa_centavos) || data.tarifa_centavos < 0
      || !Number.isSafeInteger(data.umbral_gratis_centavos) || data.umbral_gratis_centavos < 0
      || typeof data.envio_gratis_habilitado !== 'boolean') return null;
    return { tarifa_centavos: data.tarifa_centavos, umbral_gratis_centavos: data.umbral_gratis_centavos,
      envio_gratis_habilitado: data.envio_gratis_habilitado };
  } catch { return null; }
});

import 'server-only';

import { createCatalogClient } from '@/utils/supabase/catalog-client';
import { localProductImageSrc, usesLocalProductImages } from '@/lib/product-image-url';
import type { CatalogProduct, ProductVariant } from '@/types/catalog.types';

interface CatalogRow {
  id: string;
  slug: string;
  nombre_es: string;
  nombre_en: string | null;
  descripcion_es: string | null;
  descripcion_en: string | null;
  categoria: string;
  etiqueta_es: string | null;
  etiqueta_en: string | null;
  variantes_producto: {
    id: string;
    sku: string;
    talla: string;
    color: string;
    precio_centavos: number;
  }[];
  imagenes_producto: { ruta: string; orden: number }[];
}

interface AvailabilityRow {
  variante_id: string;
  disponible: boolean;
}

const CATALOG_SELECT = `
  id,
  slug,
  nombre_es,
  nombre_en,
  descripcion_es,
  descripcion_en,
  categoria,
  etiqueta_es,
  etiqueta_en,
  variantes_producto (id, sku, talla, color, precio_centavos),
  imagenes_producto (ruta, orden)
`;

const SIZE_ORDER = ['S', 'M', 'L', 'XL'];

function getSizeOrder(size: string): number {
  const index = SIZE_ORDER.indexOf(size);
  return index === -1 ? 99 : index;
}

// Consultar solo los booleanos publicos, nunca las cantidades privadas.
async function getAvailability(
  supabase: ReturnType<typeof createCatalogClient>
): Promise<Map<string, boolean>> {
  const { data, error } = await supabase.rpc('obtener_disponibilidad');

  if (error || !Array.isArray(data)) {
    console.error('[Catalog] Error al consultar disponibilidad:', error?.code);
    throw new Error('No fue posible consultar la disponibilidad.');
  }

  return new Map(
    (data as AvailabilityRow[]).map((row) => [row.variante_id, row.disponible === true])
  );
}

function mapProduct(
  row: CatalogRow,
  locale: string,
  supabase: ReturnType<typeof createCatalogClient>,
  availability: ReadonlyMap<string, boolean>
): CatalogProduct {
  const isEn = locale === 'en';
  const variants: ProductVariant[] = row.variantes_producto
    .map((variant) => ({
      id: variant.id,
      sku: variant.sku,
      size: variant.talla,
      color: variant.color,
      priceCents: variant.precio_centavos,
      // Si falta un registro de disponibilidad, no permitir comprar.
      available: availability.get(variant.id) === true,
    }))
    .sort((a, b) =>
      getSizeOrder(a.size) - getSizeOrder(b.size) ||
      a.size.localeCompare(b.size) ||
      a.color.localeCompare(b.color)
    );

  const images = [...row.imagenes_producto]
    .sort((a, b) => a.orden - b.orden || a.ruta.localeCompare(b.ruta))
    .map((image) => usesLocalProductImages()
      ? localProductImageSrc(row.id, image.ruta)
      : supabase.storage.from('productos').getPublicUrl(image.ruta).data.publicUrl)
    .filter((image): image is string => image !== null);

  const price = variants.length > 0
    ? Math.min(...variants.map((variant) => variant.priceCents)) / 100
    : null;

  return {
    id: row.id,
    slug: row.slug,
    title: isEn ? row.nombre_en || row.nombre_es : row.nombre_es,
    titleEs: row.nombre_es,
    titleEn: row.nombre_en || row.nombre_es,
    price,
    image: images[0] ?? null,
    gallery: images.slice(1),
    tag: isEn ? row.etiqueta_en || row.etiqueta_es || '' : row.etiqueta_es || '',
    description: row.descripcion_es ?? '',
    descriptionEn: row.descripcion_en || row.descripcion_es || '',
    category: row.categoria,
    variants,
  };
}

export async function getCatalogProducts(locale = 'es'): Promise<CatalogProduct[]> {
  const supabase = createCatalogClient();
  const [{ data, error }, availability] = await Promise.all([
    supabase.from('productos').select(CATALOG_SELECT)
      .eq('estado', 'publicado').order('slug', { ascending: true }),
    getAvailability(supabase),
  ]);

  if (error) {
    console.error('[Catalog] Error al consultar productos:', error.code);
    throw new Error('No fue posible cargar el catalogo.');
  }

  return (data as CatalogRow[]).map((product) => mapProduct(product, locale, supabase, availability));
}

export async function getCatalogProduct(slug: string, locale = 'es'): Promise<CatalogProduct | null> {
  const supabase = createCatalogClient();
  const { data, error } = await supabase.from('productos').select(CATALOG_SELECT)
    .eq('slug', slug).eq('estado', 'publicado').maybeSingle();

  if (error) {
    console.error('[Catalog] Error al consultar producto:', error.code);
    throw new Error('No fue posible cargar el producto.');
  }

  if (!data) return null;

  const availability = await getAvailability(supabase);
  return mapProduct(data as CatalogRow, locale, supabase, availability);
}


import 'server-only';

import { createCatalogClient } from '@/utils/supabase/catalog-client';

import type {
  CatalogProduct,
  ProductVariant,
} from '@/types/catalog.types';

// ==========================================
// TIPOS DE LA BASE DE DATOS
// ==========================================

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

  imagenes_producto: {
    ruta: string;
    orden: number;
  }[];
}

// ==========================================
// CONFIGURACION DE CONSULTAS
// ==========================================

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
  variantes_producto (
    id,
    sku,
    talla,
    color,
    precio_centavos
  ),
  imagenes_producto (
    ruta,
    orden
  )
`;

const SIZE_ORDER = ['S', 'M', 'L', 'XL'];

function getSizeOrder(size: string): number {
  const index = SIZE_ORDER.indexOf(size);

  return index === -1 ? 99 : index;
}

// ==========================================
// TRANSFORMACION DE PRODUCTOS
// ==========================================

function mapProduct(
  row: CatalogRow,
  locale: string,
  supabase: ReturnType<typeof createCatalogClient>
): CatalogProduct {
  const isEn = locale === 'en';

  // Ordenar las variantes por talla y color.

  const variants: ProductVariant[] =
    row.variantes_producto
      .map((variant) => ({
        id: variant.id,
        sku: variant.sku,
        size: variant.talla,
        color: variant.color,
        priceCents: variant.precio_centavos,
      }))
      .sort(
        (a, b) =>
          getSizeOrder(a.size) - getSizeOrder(b.size) ||
          a.size.localeCompare(b.size) ||
          a.color.localeCompare(b.color)
      );

  // Ordenar las fotografias.

  const images = [...row.imagenes_producto]
    .sort(
      (a, b) =>
        a.orden - b.orden ||
        a.ruta.localeCompare(b.ruta)
    )
    .map((image) => {
      const { data } = supabase.storage
        .from('productos')
        .getPublicUrl(image.ruta);

      return data.publicUrl;
    });

  // Obtener el precio minimo de las variantes.

  const price =
    variants.length > 0
      ? Math.min(
          ...variants.map(
            (variant) => variant.priceCents
          )
        ) / 100
      : null;

  return {
    id: row.id,

    slug: row.slug,

    title: isEn
      ? row.nombre_en || row.nombre_es
      : row.nombre_es,

    price,

    image: images[0] ?? null,

    gallery: images.slice(1),

    tag: isEn
      ? row.etiqueta_en || row.etiqueta_es || ''
      : row.etiqueta_es || '',

    description: row.descripcion_es ?? '',

    descriptionEn:
      row.descripcion_en ||
      row.descripcion_es ||
      '',

    category: row.categoria,

    variants,
  };
}

// ==========================================
// OBTENER TODOS LOS PRODUCTOS PUBLICADOS
// ==========================================

export async function getCatalogProducts(
  locale: string = 'es'
): Promise<CatalogProduct[]> {
  const supabase = createCatalogClient();

  const { data, error } = await supabase
    .from('productos')
    .select(CATALOG_SELECT)
    .eq('estado', 'publicado')
    .order('slug', { ascending: true });

  if (error) {
    console.error(
      '[Catalog] Error al consultar productos:',
      error.code
    );

    throw new Error(
      'No fue posible cargar el catalogo.'
    );
  }

  return (data as CatalogRow[]).map((product) =>
    mapProduct(product, locale, supabase)
  );
}

// ==========================================
// OBTENER UN PRODUCTO POR SLUG
// ==========================================

export async function getCatalogProduct(
  slug: string,
  locale: string = 'es'
): Promise<CatalogProduct | null> {
  const supabase = createCatalogClient();

  const { data, error } = await supabase
    .from('productos')
    .select(CATALOG_SELECT)
    .eq('slug', slug)
    .eq('estado', 'publicado')
    .maybeSingle();

  if (error) {
    console.error(
      '[Catalog] Error al consultar producto:',
      error.code
    );

    throw new Error(
      'No fue posible cargar el producto.'
    );
  }

  if (!data) {
    return null;
  }

  return mapProduct(
    data as CatalogRow,
    locale,
    supabase
  );
}

import 'server-only';

import { GALLERY_VERSION, PRODUCT_UUID } from '@/lib/product-image-rules';

export interface GalleryImage {
  id: string;
  ruta: string;
  alt_es: string | null;
  alt_en: string | null;
  orden: number;
}

export interface ProductGallery {
  id: string;
  slug: string;
  nombre_es: string;
  nombre_en: string | null;
  estado: 'borrador' | 'publicado' | 'archivado';
  imagenes: GalleryImage[];
  version: string;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function optionalString(value: unknown): value is string | null {
  return value === null || typeof value === 'string';
}

function isGalleryImage(value: unknown): value is GalleryImage {
  return isRecord(value) &&
    typeof value.id === 'string' && PRODUCT_UUID.test(value.id) &&
    typeof value.ruta === 'string' &&
    optionalString(value.alt_es) && optionalString(value.alt_en) &&
    typeof value.orden === 'number' && Number.isInteger(value.orden) && value.orden >= 0;
}

export function parseProductGallery(data: unknown, productId: string): ProductGallery | null {
  if (!Array.isArray(data) || data.length !== 1) return null;
  const row: unknown = data[0];
  if (!isRecord(row) || row.id !== productId ||
      typeof row.slug !== 'string' || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(row.slug) ||
      typeof row.nombre_es !== 'string' || !optionalString(row.nombre_en) ||
      (row.estado !== 'borrador' && row.estado !== 'publicado' && row.estado !== 'archivado') ||
      typeof row.version !== 'string' || !GALLERY_VERSION.test(row.version) ||
      !Array.isArray(row.imagenes) || !row.imagenes.every(isGalleryImage)) return null;
  const images = row.imagenes as GalleryImage[];
  if (new Set(images.map(image => image.id)).size !== images.length) return null;
  return {
    id: productId, slug: row.slug, nombre_es: row.nombre_es,
    nombre_en: row.nombre_en, estado: row.estado, version: row.version,
    imagenes: images,
  };
}

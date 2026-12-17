import 'server-only';

import { isProductImagePath } from '@/lib/product-image-rules';

export function usesLocalProductImages(): boolean {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  return url === 'http://127.0.0.1:54321' || url === 'http://127.0.0.1:54321/';
}

// Para el entorno local, una ruta del mismo origen evita exponer localhost
// al navegador movil y no requiere habilitar IP privadas en Next Image.
export function localProductImageSrc(productId: string, path: string): string | null {
  if (!usesLocalProductImages() || !isProductImagePath(productId, path)) return null;
  return '/api/catalog/product-images/' + path;
}

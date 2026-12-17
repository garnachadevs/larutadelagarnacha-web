import { usesLocalProductImages } from '@/lib/product-image-url';
import { isProductImagePath, imageInputFormat, PRODUCT_IMAGE_OUTPUT_LIMIT } from '@/lib/product-image-rules';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

function missing() {
  return new Response(null, { status: 404, headers: { 'Cache-Control': 'no-store' } });
}

// Ruta de lectura local. No se pasa ninguna URL, cookie, clave o cabecera
// del navegador a Storage. No permite redirecciones ni destinos arbitrarios.
export async function GET(
  _request: Request,
  { params }: { params: Promise<{ productId: string; file: string }> },
) {
  const { productId, file } = await params;
  const path = productId + '/' + file;
  if (!usesLocalProductImages() || !isProductImagePath(productId, path)) return missing();

  try {
    const response = await fetch('http://127.0.0.1:54321/storage/v1/object/public/productos/' + path, {
      cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(8000),
    });
    if (!response.ok || response.headers.get('content-type')?.split(';')[0].trim() !== 'image/webp' || !response.body) {
      await response.body?.cancel();
      return missing();
    }
    const size = response.headers.get('content-length');
    if (size !== null && (!/^[0-9]+$/.test(size) || Number(size) > PRODUCT_IMAGE_OUTPUT_LIMIT)) {
      await response.body.cancel();
      return missing();
    }
    const reader = response.body.getReader();
    const chunks: Uint8Array[] = [];
    let total = 0;
    try {
      while (true) {
        const part = await reader.read();
        if (part.done) break;
        total += part.value.byteLength;
        if (total > PRODUCT_IMAGE_OUTPUT_LIMIT) {
          await reader.cancel();
          return missing();
        }
        chunks.push(part.value);
      }
    } finally {
      reader.releaseLock();
    }
    const data = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) {
      data.set(chunk, offset);
      offset += chunk.byteLength;
    }
    if (imageInputFormat(data) !== 'webp') return missing();
    return new Response(data, {
      status: 200,
      headers: {
        'Content-Type': 'image/webp',
        'Content-Length': String(total),
        'X-Content-Type-Options': 'nosniff',
        'Cache-Control': 'no-store',
      },
    });
  } catch {
    return missing();
  }
}

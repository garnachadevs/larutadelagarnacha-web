export const PRODUCT_IMAGE_COUNT_LIMIT = 8;
export const PRODUCT_IMAGE_INPUT_LIMIT = 5 * 1024 * 1024;
export const PRODUCT_IMAGE_OUTPUT_LIMIT = 2 * 1024 * 1024;
export const PRODUCT_IMAGE_PIXEL_LIMIT = 24_000_000;
export const PRODUCT_IMAGE_MIME_TYPES = ['image/jpeg', 'image/png', 'image/webp'] as const;

export const PRODUCT_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
export const GALLERY_VERSION = /^[0-9a-f]{32}$/;

export function isProductImagePath(productId: string, path: string): boolean {
  if (!PRODUCT_UUID.test(productId)) return false;
  const parts = path.split('/');
  return parts.length === 2 && parts[0] === productId &&
    parts[1].endsWith('.webp') && PRODUCT_UUID.test(parts[1].slice(0, -5));
}

export function imageInputFormat(bytes: Uint8Array): 'jpeg' | 'png' | 'webp' | null {
  if (bytes.length >= 3 && bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255) return 'jpeg';
  if (bytes.length >= 8 && [137, 80, 78, 71, 13, 10, 26, 10].every((value, i) => bytes[i] === value)) return 'png';
  if (bytes.length >= 12 &&
      [82, 73, 70, 70].every((value, i) => bytes[i] === value) &&
      [87, 69, 66, 80].every((value, i) => bytes[i + 8] === value)) return 'webp';
  return null;
}

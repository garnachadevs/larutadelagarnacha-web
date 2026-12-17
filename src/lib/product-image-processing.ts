import 'server-only';

import sharp from 'sharp';
import {
  imageInputFormat,
  PRODUCT_IMAGE_INPUT_LIMIT,
  PRODUCT_IMAGE_OUTPUT_LIMIT,
  PRODUCT_IMAGE_PIXEL_LIMIT,
} from '@/lib/product-image-rules';

export async function prepareProductImage(file: File): Promise<Buffer | null> {
  if (file.size < 1 || file.size > PRODUCT_IMAGE_INPUT_LIMIT) return null;
  try {
    const input = Buffer.from(await file.arrayBuffer());
    if (input.length < 1 || input.length > PRODUCT_IMAGE_INPUT_LIMIT) return null;
    const format = imageInputFormat(input);
    if (!format || file.type !== 'image/' + format) return null;
    const options = { limitInputPixels: PRODUCT_IMAGE_PIXEL_LIMIT, failOn: 'warning' as const };
    const metadata = await sharp(input, options).metadata();
    if (metadata.format !== format || !metadata.width || !metadata.height ||
        metadata.width > 10000 || metadata.height > 10000 ||
        metadata.width * metadata.height > PRODUCT_IMAGE_PIXEL_LIMIT ||
        (metadata.pages ?? 1) !== 1) return null;

    // Sharp elimina metadatos por defecto; no usar keepMetadata/withMetadata.
    // La rotacion aplica la orientacion EXIF antes de eliminarla.
    for (const quality of [82, 65]) {
      const output = await sharp(input, options)
        .rotate()
        .resize({ width: 1600, height: 1600, fit: 'inside', withoutEnlargement: true })
        .webp({ quality })
        .toBuffer();
      if (output.length > 0 && output.length <= PRODUCT_IMAGE_OUTPUT_LIMIT &&
          imageInputFormat(output) === 'webp') return output;
    }
    return null;
  } catch {
    return null;
  }
}

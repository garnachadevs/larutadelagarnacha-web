import type { CatalogProduct, ProductVariant } from '@/types/catalog.types';

export const PRODUCT_PLACEHOLDER = '/brand/product-placeholder.svg';

export function colorLabel(color: string, isEn: boolean): string {
  const labels: Record<string, [string, string]> = {
    negro: ['Negro', 'Black'],
    blanco: ['Blanco', 'White'],
    gris: ['Gris', 'Gray'],
    rojo: ['Rojo', 'Red'],
    azul: ['Azul', 'Blue'],
    verde: ['Verde', 'Green'],
    amarillo: ['Amarillo', 'Yellow'],
    sin_color: ['Sin color', 'No color'],
  };

  return labels[color]?.[isEn ? 1 : 0] ?? color;
}

export function variantLabel(
  variant: ProductVariant,
  multipleColors: boolean,
  isEn: boolean
): string {
  const size = variant.size === 'unica'
    ? (isEn ? 'One size' : 'Única')
    : variant.size;

  return multipleColors
    ? `${size} · ${colorLabel(variant.color, isEn)}`
    : size;
}

export function priceLabel(
  product: CatalogProduct,
  selected: ProductVariant | undefined,
  locale: string
): string {
  const isEn = locale === 'en';
  const cents = selected?.priceCents;
  const price = cents !== undefined ? cents / 100 : product.price;

  if (price === null) return '—';

  const formatted = new Intl.NumberFormat(isEn ? 'en-US' : 'es-MX', {
    style: 'currency',
    currency: 'MXN',
    currencyDisplay: 'narrowSymbol',
    minimumFractionDigits: 0,
    maximumFractionDigits: 2,
  }).format(price);

  const multiplePrices = new Set(
    product.variants.map((variant) => variant.priceCents)
  ).size > 1;

  return !selected && multiplePrices
    ? `${isEn ? 'From' : 'Desde'} ${formatted}`
    : formatted;
}

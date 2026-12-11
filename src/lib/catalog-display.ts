import type { CatalogProduct, ProductVariant } from '@/types/catalog.types';

export const PRODUCT_PLACEHOLDER = '/brand/product-placeholder.svg';
export type CatalogLabel = (key: string) => string;

const COLORS = new Set(['negro', 'blanco', 'gris', 'rojo', 'azul', 'verde', 'amarillo', 'sin_color']);

export function colorLabel(color: string, t: CatalogLabel): string {
  return COLORS.has(color) ? t(`colors.${color}`) : color;
}

export function sizeLabel(size: string, t: CatalogLabel): string {
  return size === 'unica' ? t('oneSize') : size;
}

export function variantLabel(variant: ProductVariant, multipleColors: boolean, t: CatalogLabel): string {
  const size = sizeLabel(variant.size, t);
  return multipleColors ? `${size} · ${colorLabel(variant.color, t)}` : size;
}

export function priceLabel(product: CatalogProduct, selected: ProductVariant | undefined, locale: string, t: CatalogLabel): string {
  const price = selected ? selected.priceCents / 100 : product.price;
  if (price === null) return '—';
  const formatted = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    style: 'currency', currency: 'MXN', currencyDisplay: 'narrowSymbol',
    minimumFractionDigits: 0, maximumFractionDigits: 2,
  }).format(price);
  const multiplePrices = new Set(product.variants.map(variant => variant.priceCents)).size > 1;
  return !selected && multiplePrices ? `${t('from')} ${formatted}` : formatted;
}

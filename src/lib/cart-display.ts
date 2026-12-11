import type { CartItem } from '@/types/home.types';
import { colorLabel, type CatalogLabel } from './catalog-display';
import { formatTourDate } from './tour-display';

export function cartItemTitle(item: CartItem, locale: string, t: CatalogLabel): string {
  // No traducir por aproximación los nombres antiguos o los nombres comerciales.
  const localized = locale === 'en' ? item.titleEn || item.titleEs : item.titleEs || item.titleEn;
  if (!localized) return item.title;
  return item.type === 'product' && item.color ? `${localized} · ${colorLabel(item.color, t)}` : localized;
}

export function cartItemDate(item: CartItem, locale: string): string | undefined {
  if (item.type !== 'tour') return undefined;
  if (item.tourStartsAt && Number.isFinite(Date.parse(item.tourStartsAt))) {
    return formatTourDate(item.tourStartsAt, locale);
  }
  // Las fechas antiguas ya están formateadas: no intentar interpretarlas.
  return item.tourDate;
}

export function hasLegacyCartItem(item: CartItem): boolean {
  return !item.titleEs || !item.titleEn || (item.type === 'tour' && !item.tourStartsAt);
}

export const FEATURED_TOUR_SLUGS = ['centro-historico', 'merced-jamaica', 'ultimate-taco'] as const;

export function formatTourPrice(cents: number, locale: string): string {
  return new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    style: 'currency', currency: 'MXN', currencyDisplay: 'narrowSymbol', minimumFractionDigits: cents % 100 === 0 ? 0 : 2,
    maximumFractionDigits: 2,
  }).format(cents / 100) + ' MXN';
}

export function formatTourDate(value: string, locale: string): string {
  return new Intl.DateTimeFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    timeZone: 'America/Mexico_City', weekday: 'short', day: 'numeric', month: 'short',
    year: 'numeric', hour: 'numeric', minute: '2-digit',
  }).format(new Date(value));
}

export function normalizeTourRoute(route: string | undefined): string | undefined {
  if (route === 'la-merced-jamaica') return 'merced-jamaica';
  if (route === 'ultimate-taco-tour') return 'ultimate-taco';
  return route;
}

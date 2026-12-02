import { getTours } from '@/lib/tours';
import { normalizeTourRoute } from '@/lib/tour-display';
import ToursPageClient from './ToursPageClient';

export const dynamic = 'force-dynamic';

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<{ route?: string | string[] }>;
}

export default async function ToursPage({ params, searchParams }: Props) {
  const [{ locale }, { route }] = await Promise.all([params, searchParams]);
  const tours = await getTours(locale);
  const initialRoute = normalizeTourRoute(typeof route === 'string' ? route : undefined);
  return <ToursPageClient key={initialRoute ?? 'catalog'} tours={tours} initialRoute={initialRoute} />;
}

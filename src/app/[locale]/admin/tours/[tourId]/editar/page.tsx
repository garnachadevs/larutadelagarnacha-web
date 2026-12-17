import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';

import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from '../../../AdminShell';
import TourForm, { type EditableTour } from '../../nuevo/TourForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string; tourId: string }>;
}

export default async function EditTourPage({ params }: Props) {
  const { locale: rawLocale, tourId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const t = await getTranslations({ locale, namespace: 'AdminTourForm' });

  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(tourId)) {
    notFound();
  }

  const { data, error } = await supabase.rpc('obtener_tour_admin', {
    p_tour_id: tourId,
  });

  if (error?.code === '42501') notFound();

  if (error || !Array.isArray(data)) {
    return (
      <AdminShell locale={locale} active="tours">
        <div className="space-y-5">
          <h1 className="text-3xl font-black text-zinc-900">{t('editTitle')}</h1>
          <p role="alert" className="rounded-xl border border-red-200 bg-red-50 p-5 text-sm text-red-800">
            {t('editLoadError')}
          </p>
          <Link href={`/${locale}/admin/tours`} className="text-sm font-bold text-orange-700">
            {t('cancel')}
          </Link>
        </div>
      </AdminShell>
    );
  }

  if (data.length !== 1) notFound();
  const tour = data[0] as EditableTour;

  if (
    tour.id !== tourId.toLowerCase() ||
    (tour.estado !== 'borrador' && tour.estado !== 'publicado') ||
    !/^[0-9a-f]{32}$/.test(tour.version)
  ) {
    notFound();
  }

  return (
    <AdminShell locale={locale} active="tours">
      <div className="space-y-6">
        <h1 className="text-3xl font-black text-zinc-900">{t('editTitle')}</h1>
        <TourForm key={tour.id} locale={locale} initialTour={tour} />
      </div>
    </AdminShell>
  );
}

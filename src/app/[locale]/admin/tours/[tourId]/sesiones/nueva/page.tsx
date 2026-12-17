import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';

import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from '../../../../AdminShell';
import SessionForm from './SessionForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{
    locale: string;
    tourId: string;
  }>;
}

interface TourOption {
  id: string;
  nombre_es: string;
  nombre_en: string | null;
  estado: string;
}

export default async function NewSessionPage({ params }: Props) {
  const { locale: rawLocale, tourId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';

  const { supabase } = await requireAdminPanel(locale);

  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(tourId)) {
    notFound();
  }

  const { data, error } = await supabase.rpc('listar_tours_admin');

  if (error || !Array.isArray(data)) {
    notFound();
  }

  const tour = (data as TourOption[]).find(
    item => item.id === tourId && item.estado !== 'archivado',
  );

  if (!tour) {
    notFound();
  }

  const t = await getTranslations({
    locale,
    namespace: 'AdminSessionForm',
  });

  return (
    <AdminShell locale={locale} active="tours">
      <div className="space-y-6">
        <div>
          <h1 className="text-3xl font-black text-zinc-900">
            {t('title')}
          </h1>

          <p className="mt-2 text-zinc-500">
            {locale === 'en'
              ? tour.nombre_en || tour.nombre_es
              : tour.nombre_es}
          </p>
        </div>

        <SessionForm locale={locale} tourId={tour.id} />
      </div>
    </AdminShell>
  );
}

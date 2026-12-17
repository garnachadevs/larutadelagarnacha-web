import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';

import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from '../../../../../AdminShell';
import PublishSessionForm from './PublishSessionForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Session {
  id: string;
  fecha_inicio: string;
  fecha_fin: string;
  ventas_desde: string;
  ventas_hasta: string;
  precio_centavos: number;
  capacidad: number;
  estado: string;
}

interface Tour {
  id: string;
  nombre_es: string;
  nombre_en: string | null;
  estado: string;
  sesiones: Session[];
}

interface Props {
  params: Promise<{
    locale: string;
    tourId: string;
    sessionId: string;
  }>;
}

export default async function PublishSessionPage({ params }: Props) {
  const { locale: rawLocale, tourId, sessionId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';

  const { supabase } = await requireAdminPanel(locale);

  const { data, error } = await supabase.rpc('listar_tours_admin');

  if (error || !Array.isArray(data)) {
    notFound();
  }

  const tour = (data as Tour[]).find(
    item => item.id === tourId && item.estado !== 'archivado',
  );

  const session = tour?.sesiones.find(
    item => item.id === sessionId && item.estado === 'borrador',
  );

  if (!tour || !session) {
    notFound();
  }

  const t = await getTranslations({
    locale,
    namespace: 'AdminPublishSession',
  });

  const date = new Intl.DateTimeFormat(
    locale === 'en' ? 'en-US' : 'es-MX',
    {
      dateStyle: 'medium',
      timeStyle: 'short',
      timeZone: 'America/Mexico_City',
    },
  );

  const currency = new Intl.NumberFormat(
    locale === 'en' ? 'en-US' : 'es-MX',
    {
      style: 'currency',
      currency: 'MXN',
      currencyDisplay: 'code',
    },
  );

  const details = [
    {
      label: t('starts'),
      value: date.format(new Date(session.fecha_inicio)),
    },
    {
      label: t('ends'),
      value: date.format(new Date(session.fecha_fin)),
    },
    {
      label: t('price'),
      value: currency.format(session.precio_centavos / 100),
    },
    {
      label: t('capacity'),
      value: session.capacidad,
    },
    {
      label: t('salesFrom'),
      value: date.format(new Date(session.ventas_desde)),
    },
    {
      label: t('salesUntil'),
      value: date.format(new Date(session.ventas_hasta)),
    },
  ];

  return (
    <AdminShell locale={locale} active="tours">
      <section className="mx-auto max-w-3xl space-y-6 rounded-2xl border border-zinc-200 bg-white p-6 shadow-sm sm:p-8">
        <div>
          <h1 className="text-2xl font-black text-zinc-900">
            {t('title')}
          </h1>

          <p className="mt-2 font-bold text-zinc-700">
            {locale === 'en'
              ? tour.nombre_en || tour.nombre_es
              : tour.nombre_es}
          </p>
        </div>

        <dl className="space-y-3 rounded-xl bg-zinc-50 p-4 text-sm">
          {details.map(item => (
            <div
              key={item.label}
              className="flex flex-wrap justify-between gap-2"
            >
              <dt className="text-zinc-500">{item.label}</dt>
              <dd className="font-semibold text-zinc-900">
                {item.value}
              </dd>
            </div>
          ))}
        </dl>

        <div className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">
          {t('notice')}
        </div>

        <PublishSessionForm
          locale={locale}
          sessionId={session.id}
        />
      </section>
    </AdminShell>
  );
}

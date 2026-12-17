import { cache } from 'react';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { CalendarDays, MapPin } from 'lucide-react';

import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from '../AdminShell';
import SessionSalesControl from './SessionSalesControl';
import SessionCancelControl from './SessionCancelControl';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const getRequestNow = cache(() => Date.now());

interface Props {
  params: Promise<{ locale: string }>;
}

interface Session {
  id: string;
  fecha_inicio: string;
  fecha_fin: string;
  ventas_desde: string;
  ventas_hasta: string;
  precio_centavos: number;
  capacidad: number;
  reservados: number;
  vendidos: number;
  disponibles: number;
  entrega_merch_habilitada: boolean;
  ventas_suspendidas: boolean;
  tiene_compromisos: boolean;
  tiene_asignaciones: boolean;
  cancelable: boolean;
  version_cancelacion: string;
  estado: string;
}

interface Tour {
  id: string;
  slug: string;
  nombre_es: string;
  nombre_en: string | null;
  zona: string;
  paradas: number;
  estado: string;
  sesiones: Session[];
}

export default async function AdminToursPage({ params }: Props) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';

  const { supabase } = await requireAdminPanel(locale);

  const t = await getTranslations({
    locale,
    namespace: 'AdminTours',
  });

  const { data, error } = await supabase.rpc('listar_tours_admin');

  if (error?.code === '42501') {
    notFound();
  }

  const tours = Array.isArray(data) ? data as Tour[] : [];
  const nowMs = getRequestNow();

  const dateFormatter = new Intl.DateTimeFormat(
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

  const statuses: Record<string, string> = {
    borrador: t('draft'),
    publicado: t('published'),
    archivado: t('archived'),
    programada: t('scheduled'),
    cancelada: t('cancelled'),
    finalizada: t('finished'),
  };

  return (
    <AdminShell locale={locale} active="tours">
      <div className="space-y-6">
        <div>
          <h1 className="text-3xl font-black tracking-tight text-zinc-900">
            {t('title')}
          </h1>

          <p className="mt-2 text-sm text-zinc-500">
            {t('timezone')}
          </p>
        </div>

        <div className="flex justify-end">
          <Link
            href={`/${locale}/admin/tours/nuevo`}
            className="rounded-xl bg-orange-600 px-5 py-3 text-sm font-bold text-white hover:bg-orange-700"
          >
            + {t('newTour')}
          </Link>
        </div>

        {error || !Array.isArray(data) ? (
          <div role="alert" className="rounded-xl border border-red-200 bg-red-50 p-5 text-sm text-red-800">
            {t('loadError')}
          </div>
        ) : tours.length === 0 ? (
          <p className="rounded-xl border border-zinc-200 p-6 text-zinc-500">
            {t('empty')}
          </p>
        ) : tours.map(tour => (
          <article
            key={tour.id}
            className="overflow-hidden rounded-2xl border border-zinc-200 bg-white shadow-sm"
          >
            <div className="border-b border-zinc-200 p-6">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div>
                  <h2 className="text-xl font-black text-zinc-900">
                    {locale === 'en'
                      ? tour.nombre_en || tour.nombre_es
                      : tour.nombre_es}
                  </h2>

                  <div className="mt-2 flex flex-wrap items-center gap-2 text-sm text-zinc-500">
                    <MapPin className="h-4 w-4 text-orange-600" />
                    <span>{tour.zona}</span>
                    <span>·</span>
                    <span>{t('stops')}: {tour.paradas}</span>
                  </div>
                </div>

                <span className={`rounded-full px-3 py-1 text-xs font-bold ${
                  tour.estado === 'publicado'
                    ? 'bg-green-50 text-green-700'
                    : 'bg-zinc-100 text-zinc-600'
                }`}>
                  {statuses[tour.estado] || tour.estado}
                </span>

                {(tour.estado === 'borrador' || tour.estado === 'publicado') && (
                  <Link
                    href={`/${locale}/admin/tours/${tour.id}/editar`}
                    className="rounded-xl border border-zinc-200 px-4 py-2 text-sm font-bold text-zinc-700 hover:bg-zinc-50"
                  >
                    {t('editTour')}
                  </Link>
                )}

                {tour.estado !== 'archivado' && (
                  <Link
                    href={`/${locale}/admin/tours/${tour.id}/sesiones/nueva`}
                    className="rounded-xl border border-orange-200 px-4 py-2 text-sm font-bold text-orange-700 hover:bg-orange-50"
                  >
                    + {t('newSession')}
                  </Link>
                )}
              </div>
            </div>

            <div className="space-y-4 bg-zinc-50 p-4 sm:p-6">
              <h3 className="flex items-center gap-2 font-bold text-zinc-900">
                <CalendarDays className="h-5 w-5 text-orange-600" />
                {t('sessions')} ({tour.sesiones.length})
              </h3>

              {tour.sesiones.length === 0 && (
                <p className="text-sm text-zinc-500">
                  {t('emptySessions')}
                </p>
              )}

              {tour.sesiones.map(session => (
                <div
                  key={session.id}
                  className="rounded-xl border border-zinc-200 bg-white p-5"
                >
                  <div className="flex flex-wrap justify-between gap-3">
                    <div>
                      <p className="font-bold text-zinc-900">
                        {dateFormatter.format(new Date(session.fecha_inicio))}
                      </p>

                      <p className="mt-1 text-sm text-zinc-500">
                        {t('ends')}: {dateFormatter.format(new Date(session.fecha_fin))}
                      </p>
                    </div>

                    <div className="text-right">
                      <p className="font-black text-orange-600">
                        {currency.format(session.precio_centavos / 100)}
                      </p>

                      <p className="mt-1 text-xs text-zinc-500">
                        {statuses[session.estado] || session.estado}
                      </p>

                      {session.ventas_suspendidas === true && (
                        <span className="mt-2 inline-block rounded-full bg-amber-50 px-3 py-1 text-xs font-bold text-amber-800">
                          {t('salesSuspended')}
                        </span>
                      )}
                    </div>
                  </div>

                  <div className="mt-5 grid grid-cols-2 gap-3 sm:grid-cols-4">
                    {[
                      { label: t('capacity'), value: session.capacidad },
                      { label: t('reserved'), value: session.reservados },
                      { label: t('sold'), value: session.vendidos },
                      { label: t(session.estado === 'cancelada' ? 'cancelledCapacityLabel' : 'available'), value: session.disponibles },
                    ].map(metric => (
                      <div
                        key={metric.label}
                        className="rounded-lg bg-zinc-50 p-3"
                      >
                        <p className="text-xl font-black text-zinc-900">
                          {metric.value}
                        </p>
                        <p className="text-xs text-zinc-500">
                          {metric.label}
                        </p>
                      </div>
                    ))}
                  </div>

                  <dl className="mt-5 space-y-2 border-t border-zinc-100 pt-4 text-sm text-zinc-600">
                    <div>
                      <dt className="font-semibold">{t('salesFrom')}</dt>
                      <dd>{dateFormatter.format(new Date(session.ventas_desde))}</dd>
                    </div>
                    <div>
                      <dt className="font-semibold">{t('salesUntil')}</dt>
                      <dd>{dateFormatter.format(new Date(session.ventas_hasta))}</dd>
                    </div>
                    <div>
                      <dt className="font-semibold">{t('pickup')}</dt>
                      <dd>{session.entrega_merch_habilitada
                        ? t('enabled')
                        : t('disabled')}</dd>
                    </div>
                  </dl>

                  {session.estado === 'cancelada' ? (
                    <p className="mt-4 rounded-lg bg-zinc-50 p-3 text-sm text-zinc-600">
                      {t('cancelledSessionNotice')}
                    </p>
                  ) : (
                    (session.estado === 'borrador' || session.estado === 'programada') &&
                    session.cancelable === false &&
                    (session.tiene_compromisos === true || session.tiene_asignaciones === true) && (
                      <p className="mt-4 rounded-lg bg-amber-50 p-3 text-sm text-amber-800">
                        {t('cancelSessionBlockedHistory')}
                      </p>
                    )
                  )}

                  {tour.estado !== 'archivado' &&
                    (session.estado === 'borrador' ||
                      (session.estado === 'programada' && tour.estado === 'publicado')) &&
                    new Date(session.fecha_inicio).getTime() > nowMs && (
                    <div className="mt-5 flex flex-wrap justify-end gap-3 border-t border-zinc-100 pt-4">
                      <Link
                        href={`/${locale}/admin/tours/${tour.id}/sesiones/${session.id}/editar`}
                        className="rounded-xl border border-zinc-200 px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50"
                      >
                        {t('editSession')}
                      </Link>
                      {tour.estado === 'publicado' &&
                        session.estado === 'programada' &&
                        typeof session.ventas_suspendidas === 'boolean' &&
                        new Date(session.ventas_hasta).getTime() > nowMs && (
                          <SessionSalesControl
                            key={`${session.id}:${session.ventas_suspendidas}`}
                            locale={locale}
                            sessionId={session.id}
                            suspended={session.ventas_suspendidas}
                          />
                        )}
                      {session.cancelable === true &&
                        typeof session.version_cancelacion === 'string' &&
                        /^[0-9a-f]{32}$/.test(session.version_cancelacion) && (
                          <SessionCancelControl
                            key={`cancel:${session.id}:${session.version_cancelacion}`}
                            locale={locale}
                            sessionId={session.id}
                            version={session.version_cancelacion}
                          />
                        )}
                      {session.estado === 'borrador' && (
                        <Link
                          href={`/${locale}/admin/tours/${tour.id}/sesiones/${session.id}/publicar`}
                          className="rounded-xl bg-orange-600 px-4 py-2.5 text-sm font-bold text-white hover:bg-orange-700"
                        >
                          {t('publishSession')}
                        </Link>
                      )}
                    </div>
                  )}
                </div>
              ))}
            </div>
          </article>
        ))}
      </div>
    </AdminShell>
  );
}

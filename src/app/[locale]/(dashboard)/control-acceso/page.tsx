import Link from 'next/link';
import { getTranslations } from 'next-intl/server';
import { notFound, redirect } from 'next/navigation';
import {
  CalendarDays,
  Clock,
  ShieldCheck,
  Users,
  RefreshCw,
} from 'lucide-react';

import { createClient } from '@/utils/supabase/server';
import { isLocalAuthTest } from '@/lib/auth-captcha';
import TicketScanner from '@/components/tickets/TicketScanner';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<{ sesion?: string | string[] }>;
}

interface Session {
  sesion_tour_id: string;
  nombre_tour: string;
  fecha_inicio: string;
  fecha_fin: string;
  estado: string;
  ventana_abierta: boolean;
  boletos_emitidos: number;
  asistentes_registrados: number;
}

export default async function AccessPage({ params, searchParams }: Props) {
  if (!isLocalAuthTest()) notFound();

  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const isEn = locale === 'en';
  const t = await getTranslations({ locale, namespace: 'AccessControl' });

  const supabase = await createClient();

  const { data: auth, error: authError } =
    await supabase.auth.getUser();

  if (authError || !auth.user) {
    redirect(`/${locale}/login`);
  }

  const { data, error } =
    await supabase.rpc('mis_sesiones_acceso_tour');

  const sessions = (data ?? []) as Session[];
  const { sesion } = await searchParams;
  const basePath = `/${locale}/control-acceso`;

  // Elegir exclusivamente entre las sesiones devueltas por el RPC autenticado.
  const selectedSession = typeof sesion === 'string'
    ? sessions.find(session => session.sesion_tour_id === sesion)
    : undefined;
  const visibleSessions = selectedSession ? [selectedSession] : sessions;
  const refreshPath = selectedSession
    ? `${basePath}?sesion=${encodeURIComponent(selectedSession.sesion_tour_id)}`
    : basePath;

  const formatter = new Intl.DateTimeFormat(
    isEn ? 'en-US' : 'es-MX',
    {
      dateStyle: 'medium',
      timeStyle: 'short',
      timeZone: 'America/Mexico_City',
    }
  );

  return (
    <section className="space-y-6">
      <div>
        <div className="mb-2 flex items-center gap-2 text-orange-600">
          <ShieldCheck className="h-5 w-5" />
          <span className="text-xs font-black uppercase tracking-widest">
            {t('staff')}
          </span>
        </div>

        <h1 className="text-3xl font-black text-zinc-900">
          {t('title')}
        </h1>

        <p className="mt-2 text-sm text-zinc-500">
          {selectedSession ? t('selectedSession') : t('subtitle')}
        </p>
      </div>

      <div className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">
        {t('test')}
      </div>

      {error ? (
        <p role="alert" className="rounded-xl bg-red-50 p-5 text-red-700">
          {t('error')}
        </p>
      ) : sessions.length === 0 ? (
        <div className="rounded-2xl border bg-white p-8 text-center">
          <ShieldCheck className="mx-auto mb-4 h-10 w-10 text-zinc-400" />

          <p className="font-bold text-zinc-900">
            {t('empty')}
          </p>

          <Link
            href={`/${locale}/mi-cuenta`}
            className="mt-4 inline-block text-sm font-semibold text-orange-600"
          >
            {t('account')}
          </Link>
        </div>
      ) : (
        <>
          {sesion !== undefined && !selectedSession && (
            <p role="alert" className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">
              {t('invalidSession')}
            </p>
          )}
          {!selectedSession && (
            <p className="text-sm font-medium text-zinc-700">{t('chooseSession')}</p>
          )}
          <div className="flex flex-wrap gap-3">
            {selectedSession && (
              <Link
                prefetch={false}
                href={basePath}
                className="inline-flex items-center rounded-xl border bg-white px-4 py-3 text-sm font-bold text-zinc-900"
              >
                {t('changeSession')}
              </Link>
            )}
            <a
              href={refreshPath}
              className="inline-flex items-center gap-2 rounded-xl border bg-white px-4 py-3 text-sm font-bold text-zinc-700"
            >
              <RefreshCw className="h-4 w-4" />
              {t('refresh')}
            </a>
          </div>

          <div className="grid gap-5">
            {visibleSessions.map(session => {
              const issued = Number(session.boletos_emitidos);
              const used = Number(session.asistentes_registrados);

              return (
                <article
                  key={session.sesion_tour_id}
                  className="overflow-hidden rounded-3xl border border-zinc-200 bg-white shadow-sm"
                >
                  <header className="space-y-3 bg-zinc-950 p-5 text-white">
                    <h2 className="text-xl font-black">
                      {session.nombre_tour}
                    </h2>

                    <div className="flex items-center gap-2 text-sm text-zinc-300">
                      <CalendarDays className="h-4 w-4 shrink-0 text-orange-400" />
                      {formatter.format(new Date(session.fecha_inicio))}
                    </div>

                    <div className="flex items-center gap-2 text-xs text-zinc-300">
                      <Clock className="h-4 w-4 shrink-0 text-orange-400" />
                      {t('ends', { date: formatter.format(new Date(session.fecha_fin)) })}
                    </div>
                  </header>

                  <div className="space-y-5 p-5">
                    <div className="flex items-center gap-3">
                      <Users className="h-8 w-8 text-orange-500" />

                      <div>
                        <p className="text-3xl font-black text-zinc-900">
                          {used} / {issued}
                        </p>
                        <p className="text-xs text-zinc-500">
                          {t('attendance')}
                        </p>
                      </div>
                    </div>

                    <progress
                      value={used}
                      max={Math.max(issued, 1)}
                      aria-label={t('progress')}
                      className="h-3 w-full accent-orange-500"
                    />

                    <p
                      className={`rounded-xl p-3 text-sm font-bold ${
                        session.ventana_abierta
                          ? 'bg-green-50 text-green-800'
                          : 'bg-amber-50 text-amber-900'
                      }`}
                    >
                      {session.ventana_abierta
                        ? t('open')
                        : t('closed')}
                    </p>

                    {selectedSession ? (
                      <TicketScanner
                        key={session.sesion_tour_id}
                        sessionId={session.sesion_tour_id}
                      />
                    ) : (
                      <Link
                        prefetch={false}
                        href={`${basePath}?sesion=${encodeURIComponent(session.sesion_tour_id)}`}
                        className="flex w-full items-center justify-center rounded-xl bg-orange-500 px-4 py-4 text-center font-bold text-white hover:bg-orange-600"
                      >
                        {t('selectSession')}
                      </Link>
                    )}
                  </div>
                </article>
              );
            })}
          </div>
        </>
      )}
    </section>
  );
}

import { cache } from 'react';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { Users, CalendarDays } from 'lucide-react';
import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from '../AdminShell';
import { RegisterStaffForm, AssignSessionForm, StaffAccessControl } from './StaffForms';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const getRequestNow = cache(() => Date.now());

interface Props {
  params: Promise<{ locale: string }>;
}

interface Assignment {
  sesion_id: string;
  nombre_es: string;
  nombre_en: string | null;
  fecha_inicio: string;
  fecha_fin: string;
  estado_sesion: string;
  activo: boolean;
}

interface Staff {
  usuario_id: string;
  nombre: string | null;
  apellido: string | null;
  email: string | null;
  activo: boolean;
  asignaciones: Assignment[];
}

interface Tour {
  nombre_es: string;
  nombre_en: string | null;
  estado: string;
  sesiones: {
    id: string;
    fecha_inicio: string;
    fecha_fin: string;
    estado: string;
  }[];
}

export default async function StaffPage({ params }: Props) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const t = await getTranslations({ locale, namespace: 'AdminStaff' });
  const [staffResult, toursResult] = await Promise.all([
    supabase.rpc('listar_colaboradores_tour_admin'),
    supabase.rpc('listar_tours_admin'),
  ]);
  if (staffResult.error?.code === '42501' || toursResult.error?.code === '42501') notFound();

  const failed = Boolean(staffResult.error || toursResult.error ||
    !Array.isArray(staffResult.data) || !Array.isArray(toursResult.data));
  const staff = failed ? [] : staffResult.data as Staff[];
  const tours = failed ? [] : toursResult.data as Tour[];
  const now = getRequestNow();
  const date = new Intl.DateTimeFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    timeZone: 'America/Mexico_City', dateStyle: 'medium', timeStyle: 'short',
  });
  const name = (item: { nombre_es: string; nombre_en: string | null }) =>
    locale === 'en' ? item.nombre_en || item.nombre_es : item.nombre_es;
  const options = tours.filter(tour => tour.estado === 'publicado')
    .flatMap(tour => tour.sesiones
      .filter(session => session.estado === 'programada' && Date.parse(session.fecha_fin) > now)
      .map(session => ({
        id: session.id,
        label: `${name(tour)} — ${date.format(new Date(session.fecha_inicio))}`,
        start: session.fecha_inicio,
      })))
    .sort((a, b) => Date.parse(a.start) - Date.parse(b.start) || a.id.localeCompare(b.id));

  return (
    <AdminShell locale={locale} active="collaborators">
      <div className="space-y-6">
        <header>
          <h1 className="text-3xl font-black text-zinc-900">{t('title')}</h1>
          <p className="mt-2 text-sm text-zinc-600">{t('subtitle')}</p>
        </header>
        {failed ? (
          <p role="alert" className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">{t('loadError')}</p>
        ) : (
          <>
            <RegisterStaffForm locale={locale} />
            <h2 className="flex items-center gap-2 text-xl font-black text-zinc-900">
              <Users className="h-5 w-5 text-orange-600" />
              {t('registered', { count: staff.length })}
            </h2>
            {!staff.length && <p className="rounded-2xl border border-zinc-200 bg-white p-5 text-sm text-zinc-600">{t('empty')}</p>}
            {staff.map(person => {
              const fullName = [person.nombre, person.apellido].filter(Boolean).join(' ');
              const assigned = new Set(person.asignaciones.filter(a => a.activo).map(a => a.sesion_id));
              const eligible = options.filter(option => !assigned.has(option.id));
              return (
                <article key={person.usuario_id} className="overflow-hidden rounded-2xl border border-zinc-200 bg-white shadow-sm">
                  <div className="space-y-4 p-5 sm:p-6">
                    <div className="flex flex-wrap items-center gap-3">
                      <div className="min-w-0 flex-1">
                        <h3 className="break-words text-lg font-black text-zinc-900">{fullName || person.email || t('unnamed')}</h3>
                        {fullName && person.email && <p className="break-all text-sm text-zinc-500">{person.email}</p>}
                      </div>
                      <span className={`rounded-full px-3 py-1 text-xs font-bold ${person.activo ? 'bg-green-50 text-green-700' : 'bg-zinc-100 text-zinc-600'}`}>
                        {t(person.activo ? 'active' : 'inactive')}
                      </span>
                    </div>
                    <div className="flex flex-wrap justify-end">
                      <StaffAccessControl key={`staff:${person.usuario_id}:${person.activo}`}
                        locale={locale} userId={person.usuario_id} active={person.activo} />
                    </div>
                  </div>
                  <div className="space-y-4 border-t border-zinc-200 bg-zinc-50 p-5 sm:p-6">
                    <h4 className="flex items-center gap-2 text-sm font-bold text-zinc-900">
                      <CalendarDays className="h-5 w-5 text-orange-600" />
                      {t('assignments', { count: assigned.size })}
                    </h4>
                    {!person.asignaciones.length && <p className="text-sm text-zinc-500">{t('noAssignments')}</p>}
                    {person.asignaciones.map(item => (
                      <div key={item.sesion_id} className="space-y-3 rounded-xl border border-zinc-200 bg-white p-4">
                        <div className="flex flex-wrap items-start gap-3">
                          <div className="min-w-0 flex-1">
                            <p className="break-words text-sm font-bold text-zinc-900">{name(item)}</p>
                            <p className="mt-1 text-xs text-zinc-600">{date.format(new Date(item.fecha_inicio))}</p>
                            {(Date.parse(item.fecha_fin) <= now || item.estado_sesion !== 'programada') && (
                              <p className="mt-1 text-xs font-semibold text-zinc-500">{t('sessionUnavailable')}</p>
                            )}
                          </div>
                          <span className={`rounded-full px-3 py-1 text-xs font-bold ${item.activo ? 'bg-green-50 text-green-700' : 'bg-zinc-100 text-zinc-600'}`}>
                            {t(item.activo ? 'assigned' : 'revoked')}
                          </span>
                        </div>
                        {item.activo && (
                          <div className="flex flex-wrap justify-end">
                            <StaffAccessControl locale={locale} userId={person.usuario_id}
                              sessionId={item.sesion_id} active={true} />
                          </div>
                        )}
                      </div>
                    ))}
                    {person.activo ? (
                      <AssignSessionForm key={`assign:${person.usuario_id}:${eligible.map(o => o.id).join(',')}`}
                        locale={locale} userId={person.usuario_id} options={eligible} />
                    ) : <p className="text-sm text-zinc-600">{t('inactiveNotice')}</p>}
                  </div>
                </article>
              );
            })}
          </>
        )}
      </div>
    </AdminShell>
  );
}

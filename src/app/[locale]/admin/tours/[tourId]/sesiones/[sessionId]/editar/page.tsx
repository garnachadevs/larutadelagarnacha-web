import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';

import { requireAdminPanel } from '@/lib/admin-auth';
import type { EditableSession } from '@/lib/admin-session-fields';
import AdminShell from '../../../../../AdminShell';
import SessionForm from '../../nueva/SessionForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string; tourId: string; sessionId: string }>;
}

export default async function EditSessionPage({ params }: Props) {
  const { locale: rawLocale, tourId: rawTourId, sessionId: rawSessionId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const tourId = rawTourId.toLowerCase();
  const sessionId = rawSessionId.toLowerCase();
  const { supabase } = await requireAdminPanel(locale);
  const t = await getTranslations({ locale, namespace: 'AdminSessionForm' });

  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
  if (!uuid.test(tourId) || !uuid.test(sessionId)) notFound();

  const { data, error } = await supabase.rpc('obtener_sesion_admin', {
    p_sesion_id: sessionId,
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
  const session = data[0] as EditableSession;

  if (session.id !== sessionId || session.tour_id !== tourId ||
      !/^[0-9a-f]{32}$/.test(session.version)) {
    notFound();
  }

  return (
    <AdminShell locale={locale} active="tours">
      <div className="space-y-6">
        <div>
          <h1 className="text-3xl font-black text-zinc-900">{t('editTitle')}</h1>
          <p className="mt-2 text-zinc-500">
            {locale === 'en' ? session.nombre_en || session.nombre_es : session.nombre_es}
          </p>
        </div>
        {session.editable ? (
          <SessionForm key={session.id} locale={locale} tourId={tourId} initialSession={session} />
        ) : (
          <div className="space-y-4 rounded-xl border border-zinc-200 bg-white p-5">
            <p role="status" className="text-sm text-zinc-700">{t('notEditable')}</p>
            <Link href={`/${locale}/admin/tours`} className="text-sm font-bold text-orange-700">
              {t('cancel')}
            </Link>
          </div>
        )}
      </div>
    </AdminShell>
  );
}

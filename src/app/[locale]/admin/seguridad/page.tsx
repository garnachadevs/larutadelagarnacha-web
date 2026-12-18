import { readAdminMfa } from '@/lib/admin-mfa';
import { getTranslations } from 'next-intl/server';
import AdminShell from '../AdminShell';
import AdminMfaForm from './AdminMfaForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

export default async function AdminSecurityPage({ params }: { params: Promise<{ locale: string }> }) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const state = await readAdminMfa(locale);
  const t = await getTranslations({ locale, namespace: 'AdminMfa' });

  return (
    <AdminShell locale={locale} active="security">
      <div className="space-y-5">
        <header>
          <h1 className="text-3xl font-black text-zinc-900">{t('title')}</h1>
          <p className="mt-2 text-sm text-zinc-600">{t('subtitle')}</p>
        </header>
        <p className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950">{t('bootstrap')}</p>
        {!state ? (
          <p role="alert" className="rounded-xl bg-red-50 p-4 text-sm text-red-900">{t('unavailable')}</p>
        ) : (
          <AdminMfaForm key={state.aal + ':' + state.approvedSession + ':' + state.verified.map(f => f.id).join(',') + ':' + state.pending.map(f => f.id).join(',')}
            locale={locale} aal={state.aal} approvedSession={state.approvedSession} hasOtherFactor={state.hasOtherFactor}
            verified={state.verified.map(f => f.id)} pending={state.pending.map(f => f.id)} />
        )}
      </div>
    </AdminShell>
  );
}

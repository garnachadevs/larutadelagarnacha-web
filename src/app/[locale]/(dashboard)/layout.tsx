import type { ReactNode } from 'react';
import { redirect } from 'next/navigation';
import { createClient } from '@/utils/supabase/server';
import DashboardShell from './DashboardShell';
import { isLocalAuthTest } from '@/lib/auth-captcha';

interface Props { children: ReactNode; params: Promise<{ locale: string }> }
export default async function DashboardLayout({ children, params }: Props) {
  const { locale } = await params;
  const supabase = await createClient();
  const { data, error } = await supabase.auth.getUser();
  if (error || !data.user) redirect(`/${locale === 'en' ? 'en' : 'es'}/login`);
  const showTickets = isLocalAuthTest();
  let showAccess = false;

  if (showTickets) {
    const { data: sessions, error: accessError } =
      await supabase.rpc('mis_sesiones_acceso_tour');

    showAccess =
      !accessError &&
      Array.isArray(sessions) &&
      sessions.length > 0;
  }

  return (
    <DashboardShell
      showTickets={showTickets}
      showAccess={showAccess}
    >
      {children}
    </DashboardShell>
  );
}

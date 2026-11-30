import type { ReactNode } from 'react';
import { redirect } from 'next/navigation';
import { createClient } from '@/utils/supabase/server';
import DashboardShell from './DashboardShell';

interface Props { children: ReactNode; params: Promise<{ locale: string }> }
export default async function DashboardLayout({ children, params }: Props) {
  const { locale } = await params;
  const supabase = await createClient();
  const { data, error } = await supabase.auth.getUser();
  if (error || !data.user) redirect(`/${locale === 'en' ? 'en' : 'es'}/login`);
  return <DashboardShell>{children}</DashboardShell>;
}

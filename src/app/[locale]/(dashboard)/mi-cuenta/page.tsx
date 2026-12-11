import { redirect } from 'next/navigation';
import { createClient } from '@/utils/supabase/server';
import { DEFAULT_AVATAR, parseAvatar, type AccountProfile } from '@/lib/profile-display';
import AccountView from './AccountView';
import { getTranslations } from 'next-intl/server';
import { readOrderHistory } from '@/lib/order-history';
import OrderHistoryList from '../OrderHistoryList';

interface Props { params: Promise<{ locale: string }> }

export default async function MiCuentaPage({ params }: Props) {
  const { locale } = await params;
  const t = await getTranslations({ locale, namespace: 'AccountPage' });
  const supabase = await createClient();
  const { data: auth, error: authError } = await supabase.auth.getUser();
  if (authError || !auth.user) redirect(`/${locale === 'en' ? 'en' : 'es'}/login`);

  const { data, error } = await supabase.from('perfiles')
    .select('id,nombre,apellido,telefono,fecha_creacion,avatar_config')
    .eq('id', auth.user.id).maybeSingle();

  if (error || !data) {
    return <div role="alert" className="rounded-2xl border border-red-200 bg-red-50 p-6 text-red-800">
      {t('profileLoadError')}
    </div>;
  }

  const profile: AccountProfile = {
    id: auth.user.id,
    email: auth.user.email ?? '',
    nombre: data.nombre,
    apellido: data.apellido,
    telefono: data.telefono,
    fecha_creacion: data.fecha_creacion,
    avatar_config: parseAvatar(data.avatar_config) ?? { ...DEFAULT_AVATAR },
  };
  const history = await readOrderHistory(supabase, auth.user.id, 0, 3);
  return <AccountView key={profile.id} initialProfile={profile} recentOrders={<OrderHistoryList history={history} locale={locale} compact />} />;
}

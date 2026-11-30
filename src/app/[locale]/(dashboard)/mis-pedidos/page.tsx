import Link from 'next/link';
import { redirect } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { Package, ArrowLeft } from 'lucide-react';
import { createClient } from '@/utils/supabase/server';

interface Props { params: Promise<{ locale: string }> }
export default async function MisPedidosPage({ params }: Props) {
  const { locale } = await params;
  const supabase = await createClient();
  const { data, error } = await supabase.auth.getUser();
  if (error || !data.user) redirect(`/${locale === 'en' ? 'en' : 'es'}/login`);
  const t = await getTranslations('AccountPage');
  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
        <div><h1 className="text-3xl font-bold text-neutral-900 flex items-center gap-2"><Package className="w-7 h-7 text-orange-500" />{t('myOrders')}</h1><p className="text-neutral-500 mt-1">{t('recentOrders')}</p></div>
        <Link href={`/${locale}/mi-cuenta`} className="inline-flex items-center gap-2 text-sm font-semibold text-orange-600 hover:text-orange-700"><ArrowLeft className="w-4 h-4" />{t('myAccount')}</Link>
      </div>
      <div className="bg-white border border-neutral-200 rounded-3xl p-6 shadow-sm text-sm text-neutral-600">{locale === 'en' ? 'Order history is not yet connected.' : 'El historial de pedidos todavía no está conectado.'}</div>
    </div>
  );
}

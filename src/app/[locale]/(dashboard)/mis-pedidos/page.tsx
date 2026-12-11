import Link from 'next/link';
import { redirect } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { Package, ArrowLeft } from 'lucide-react';
import { createClient } from '@/utils/supabase/server';
import { readOrderHistory } from '@/lib/order-history';
import OrderHistoryList from '../OrderHistoryList';

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<{ page?: string | string[] }>;
}
const PAGE_SIZE = 20;
export default async function MisPedidosPage({ params, searchParams }: Props) {
  const { locale } = await params;
  const { page: rawPage } = await searchParams;
  const requested = typeof rawPage === 'string' && /^\d{1,6}$/.test(rawPage) ? Number(rawPage) : 1;
  const page = Math.min(1000, Math.max(1, requested));
  const supabase = await createClient();
  const { data, error } = await supabase.auth.getUser();
  if (error || !data.user) redirect(`/${locale === 'en' ? 'en' : 'es'}/login`);
  const t = await getTranslations({ locale, namespace: 'AccountPage' });
  const orders = await getTranslations({ locale, namespace: 'Orders' });
  const history = await readOrderHistory(supabase, data.user.id, (page - 1) * PAGE_SIZE, PAGE_SIZE);
  const path = `/${locale}/mis-pedidos`;
  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
        <div><h1 className="text-3xl font-bold text-neutral-900 flex items-center gap-2"><Package className="w-7 h-7 text-orange-500" />{t('myOrders')}</h1><p className="text-neutral-500 mt-1">{orders('subtitle')}</p></div>
        <Link href={`/${locale}/mi-cuenta`} className="inline-flex items-center gap-2 text-sm font-semibold text-orange-700 hover:text-orange-800"><ArrowLeft className="w-4 h-4" />{t('myAccount')}</Link>
      </div>
      <p className="rounded-2xl border border-orange-200 bg-orange-50 p-4 text-sm text-orange-900">{orders('demoNotice')}</p>
      <OrderHistoryList history={history} locale={locale} />
      {(page > 1 || history.hasMore) && <nav aria-label={orders('pagination')} className="flex flex-wrap items-center justify-between gap-3 text-sm">
        {page > 1 ? <Link className="font-semibold text-orange-700 hover:underline" href={`${path}?page=${page - 1}`}>{orders('previous')}</Link> : <span />}
        <span className="text-neutral-600">{orders('page', { page })}</span>
        {history.hasMore && page < 1000 ? <Link className="font-semibold text-orange-700 hover:underline" href={`${path}?page=${page + 1}`}>{orders('next')}</Link> : <span />}
      </nav>}
    </div>
  );
}

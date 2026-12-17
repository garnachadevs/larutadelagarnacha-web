import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from '../../AdminShell';
import ProductForm from '../ProductForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string }>;
}

export default async function NewProductPage({ params }: Props) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  await requireAdminPanel(locale);
  const t = await getTranslations({ locale, namespace: 'AdminProductForm' });

  return (
    <AdminShell locale={locale} active="products">
      <div className="space-y-6">
        <h1 className="text-3xl font-black text-zinc-900">{t('newTitle')}</h1>
        <ProductForm locale={locale} />
      </div>
    </AdminShell>
  );
}

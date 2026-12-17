import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import type { EditableProduct } from '@/app/actions/admin-products';
import AdminShell from '../../../AdminShell';
import ProductForm from '../../ProductForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string; productId: string }>;
}

export default async function EditProductPage({ params }: Props) {
  const { locale: rawLocale, productId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);

  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(productId)) {
    notFound();
  }

  const { data, error } = await supabase.rpc('obtener_producto_admin', {
    p_producto_id: productId,
  });
  if (error?.code === '42501') notFound();

  const t = await getTranslations({ locale, namespace: 'AdminProductForm' });

  if (error || !Array.isArray(data)) {
    return (
      <AdminShell locale={locale} active="products">
        <div className="space-y-4">
          <h1 className="text-3xl font-black text-zinc-900">{t('editTitle')}</h1>
          <p role="alert" className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">{t('loadError')}</p>
          <Link href={`/${locale}/admin/productos`} className="inline-block text-sm font-bold text-orange-700">{t('cancel')}</Link>
        </div>
      </AdminShell>
    );
  }

  if (data.length !== 1) notFound();

  const product = data[0] as EditableProduct;
  if (
    product.id !== productId.toLowerCase() ||
    !['borrador', 'publicado'].includes(product.estado) ||
    !/^[0-9a-f]{32}$/.test(product.version)
  ) notFound();

  return (
    <AdminShell locale={locale} active="products">
      <div className="space-y-6">
        <div>
          <h1 className="text-3xl font-black text-zinc-900">{t('editTitle')}</h1>
          <p className="mt-2 break-words text-zinc-500">{locale === 'en' ? product.nombre_en || product.nombre_es : product.nombre_es}</p>
        </div>
        <ProductForm key={product.version} locale={locale} product={product} />
      </div>
    </AdminShell>
  );
}

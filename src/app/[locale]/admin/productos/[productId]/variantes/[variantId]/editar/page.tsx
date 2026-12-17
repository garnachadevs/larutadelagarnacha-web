import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import type { EditableVariant } from '@/app/actions/admin-product-variants';
import AdminShell from '../../../../../AdminShell';
import VariantForm from '../../../../VariantForm';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string; productId: string; variantId: string }>;
}

export default async function EditVariantPage({ params }: Props) {
  const { locale: rawLocale, productId, variantId } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  if (!uuid.test(productId) || !uuid.test(variantId)) notFound();

  const { data, error } = await supabase.rpc('obtener_variante_admin', { p_variante_id: variantId });
  if (error?.code === '42501') notFound();
  const t = await getTranslations({ locale, namespace: 'AdminVariantForm' });

  if (error || !Array.isArray(data)) {
    return (
      <AdminShell locale={locale} active="products">
        <div className="space-y-4">
          <h1 className="text-3xl font-black text-zinc-900">{t('editTitle')}</h1>
          <p role="alert" className="rounded-xl bg-red-50 p-4 text-sm text-red-800">{t('loadError')}</p>
          <Link href={`/${locale}/admin/productos`} className="text-sm font-bold text-orange-700">{t('back')}</Link>
        </div>
      </AdminShell>
    );
  }

  if (data.length !== 1) notFound();
  const variant = data[0] as EditableVariant;
  if (variant.id !== variantId.toLowerCase() || variant.producto_id !== productId.toLowerCase() ||
      !['borrador', 'publicado'].includes(variant.estado_producto) ||
      !/^[0-9a-f]{32}$/.test(variant.version)) notFound();

  return (
    <AdminShell locale={locale} active="products">
      <div className="space-y-6">
        <div>
          <h1 className="text-3xl font-black text-zinc-900">{t('editTitle')}</h1>
          <p className="mt-2 break-words text-zinc-500">{locale === 'en' ? variant.nombre_en || variant.nombre_es : variant.nombre_es}</p>
        </div>
        {variant.inventario_registrado ? (
          <VariantForm key={variant.version} locale={locale} productId={variant.producto_id} variant={variant} />
        ) : (
          <div className="space-y-4">
            <p role="alert" className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t('missingInventory')}</p>
            <Link href={`/${locale}/admin/productos`} className="text-sm font-bold text-orange-700">{t('back')}</Link>
          </div>
        )}
      </div>
    </AdminShell>
  );
}

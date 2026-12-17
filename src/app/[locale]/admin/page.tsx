import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import {
  Package,
  MapPin,
  CalendarDays,
  ShoppingBag,
  Ticket,
  Users,
} from 'lucide-react';

import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from './AdminShell';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string }>;
}

function readCount(value: unknown): number | null {
  const count =
    typeof value === 'number'
      ? value
      : typeof value === 'string' && /^\d+$/.test(value)
        ? Number(value)
        : NaN;

  return Number.isSafeInteger(count) && count >= 0
    ? count
    : null;
}

export default async function AdminPage({ params }: Props) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';

  const { supabase } = await requireAdminPanel(locale);

  const t = await getTranslations({
    locale,
    namespace: 'AdminPanel',
  });

  const { data, error } =
    await supabase.rpc('obtener_resumen_admin');

  if (error?.code === '42501') {
    notFound();
  }

  const summary =
    !error &&
    Array.isArray(data) &&
    data.length === 1 &&
    data[0] &&
    typeof data[0] === 'object'
      ? data[0] as Record<string, unknown>
      : null;

  const metrics = [
    {
      key: 'productos',
      label: t('products'),
      Icon: Package,
    },
    {
      key: 'tours',
      label: t('tours'),
      Icon: MapPin,
    },
    {
      key: 'sesiones',
      label: t('sessions'),
      Icon: CalendarDays,
    },
    {
      key: 'pedidos_confirmados_prueba',
      label: t('testOrders'),
      Icon: ShoppingBag,
    },
    {
      key: 'boletos_emitidos',
      label: t('tickets'),
      Icon: Ticket,
    },
    {
      key: 'asistencias',
      label: t('attendances'),
      Icon: Users,
    },
  ].map(metric => ({
    ...metric,
    value: readCount(summary?.[metric.key]),
  }));

  const valid =
    summary !== null &&
    metrics.every(metric => metric.value !== null);

  const formatter = new Intl.NumberFormat(
    locale === 'en' ? 'en-US' : 'es-MX',
  );

  return (
    <AdminShell locale={locale}>
      <div className="space-y-6">

        <div>
          <h1 className="text-3xl font-black tracking-tight text-zinc-900">
            {t('overview')}
          </h1>
        </div>

        <div className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">
          {t('testMode')}
        </div>

        {valid ? (
          <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
            {metrics.map(({ key, label, Icon, value }) => (
              <article
                key={key}
                className="rounded-2xl border border-zinc-200 bg-white p-6 shadow-sm"
              >
                <div className="mb-5 flex h-12 w-12 items-center justify-center rounded-xl bg-orange-50 text-orange-600">
                  <Icon className="h-6 w-6" />
                </div>

                <p className="text-3xl font-black text-zinc-900">
                  {formatter.format(value!)}
                </p>

                <p className="mt-2 text-sm font-medium text-zinc-600">
                  {label}
                </p>
              </article>
            ))}
          </div>
        ) : (
          <div role="alert" className="rounded-xl border border-red-200 bg-red-50 p-5 text-sm text-red-800">
            {t('statsError')}
          </div>
        )}

      </div>
    </AdminShell>
  );
}

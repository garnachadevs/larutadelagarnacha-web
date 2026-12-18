import type { ReactNode } from 'react';
import Link from 'next/link';
import { getTranslations } from 'next-intl/server';
import {
  LayoutDashboard,
  MapPin,
  Package,
  ShoppingBag,
  Wallet,
  Users,
  Truck,
  Ticket,
  ArrowLeft,
  ShieldCheck,
} from 'lucide-react';

interface Props {
  children: ReactNode;
  locale: string;
  active?: 'overview' | 'tours' | 'collaborators' | 'products' | 'orders' | 'payments' | 'shipping' | 'attendance' | 'security';
}

export default async function AdminShell({
  children,
  locale,
  active = 'overview',
}: Props) {
  const t = await getTranslations({
    locale,
    namespace: 'AdminPanel',
  });



  return (
    <section className="mx-auto max-w-[1440px] px-4 pb-12 pt-24 sm:px-6 lg:px-8">
      <div className="grid items-start gap-6 lg:grid-cols-[250px_minmax(0,1fr)]">

        <aside className="rounded-2xl bg-zinc-950 p-5 text-white shadow-lg lg:sticky lg:top-24">
          <div className="border-b border-zinc-800 pb-5">
            <p className="text-xl font-black tracking-tight text-orange-500">
              La Ruta de la Garnacha
            </p>
            <p className="mt-1 text-sm text-zinc-400">
              {t('title')}
            </p>
          </div>

          <nav className="mt-5">
            <Link
              href={`/${locale}/admin`}
              aria-current={active === 'overview' ? 'page' : undefined}
              className={`flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'overview'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <LayoutDashboard className="h-5 w-5" />
              {t('overview')}
            </Link>

            <Link
              href={`/${locale}/admin/tours`}
              aria-current={active === 'tours' ? 'page' : undefined}
              className={`mt-1 flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'tours'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <MapPin className="h-5 w-5" />
              {t('tours')}
            </Link>

            <Link
              href={`/${locale}/admin/productos`}
              aria-current={active === 'products' ? 'page' : undefined}
              className={`mt-1 flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'products'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <Package className="h-5 w-5" />
              {t('products')}
            </Link>

            <Link
              href={`/${locale}/admin/pedidos`}
              aria-current={active === 'orders' ? 'page' : undefined}
              className={`mt-1 flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'orders'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <ShoppingBag className="h-5 w-5" />
              {t('orders')}
            </Link>

            <Link
              href={`/${locale}/admin/pagos`}
              aria-current={active === 'payments' ? 'page' : undefined}
              className={`mt-1 flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'payments'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <Wallet className="h-5 w-5" />
              {t('payments')}
            </Link>

            <Link
              href={`/${locale}/admin/envios`}
              aria-current={active === 'shipping' ? 'page' : undefined}
              className={`mt-1 flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'shipping'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <Truck className="h-5 w-5" />
              {t('shipping')}
            </Link>

            <Link
              href={`/${locale}/admin/colaboradores`}
              aria-current={active === 'collaborators' ? 'page' : undefined}
              className={`mt-1 flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'collaborators'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <Users className="h-5 w-5" />
              {t('collaborators')}
            </Link>

            <Link
              href={`/${locale}/admin/asistencias`}
              aria-current={active === 'attendance' ? 'page' : undefined}
              className={`mt-1 flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'attendance'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <Ticket className="h-5 w-5" />
              {t('attendances')}
            </Link>
            <Link
              href={`/${locale}/admin/seguridad`}
              aria-current={active === 'security' ? 'page' : undefined}
              className={`mt-1 flex items-center gap-3 rounded-xl px-4 py-3 text-sm font-bold ${
                active === 'security'
                  ? 'bg-orange-600 text-white'
                  : 'text-zinc-300 hover:bg-zinc-800'
              }`}
            >
              <ShieldCheck className="h-5 w-5" />
              {t('security')}
            </Link>
          </nav>

          <div className="mt-6 border-t border-zinc-800 pt-5">
            <Link
              href={`/${locale}/mi-cuenta`}
              className="flex items-center gap-3 rounded-xl px-3 py-3 text-sm font-semibold text-zinc-300 hover:bg-zinc-800 hover:text-white"
            >
              <ArrowLeft className="h-5 w-5" />
              {t('backToAccount')}
            </Link>
          </div>
        </aside>

        <div className="min-w-0">
          {children}
        </div>

      </div>
    </section>
  );
}

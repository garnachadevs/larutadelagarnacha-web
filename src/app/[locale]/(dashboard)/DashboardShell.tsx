'use client';

import React from 'react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useLocale, useTranslations } from 'next-intl';
import { User, Package, LogOut } from 'lucide-react';
import { logout } from '@/app/actions/auth';

export default function DashboardLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const t = useTranslations('AccountPage');
  const locale = useLocale();
  const pathname = usePathname();

  const normalizedPath = pathname.replace(new RegExp(`^/${locale}`), '') || '/';

  const isAccountActive =
    normalizedPath === '/mi-cuenta' || normalizedPath.startsWith('/mi-cuenta/');
  const isOrdersActive =
    normalizedPath === '/mis-pedidos' || normalizedPath.startsWith('/mis-pedidos/');

  return (
    <div className="min-h-screen bg-neutral-50 pt-28 pb-20 px-4 sm:px-6 lg:px-8 font-sans">
      <div className="max-w-6xl mx-auto grid grid-cols-1 lg:grid-cols-12 gap-8 items-start">

        {/* MENÚ LATERAL (SIDEBAR) */}
        <aside className="lg:col-span-3 bg-white rounded-3xl border border-neutral-200 shadow-sm p-6 flex flex-col justify-between min-h-[340px]">
          <div>
            <h2 className="text-lg font-black text-zinc-900 pb-4 mb-4 border-b border-neutral-100">
              {t('sidebarTitle')}
            </h2>

            <nav className="flex flex-col gap-2">
              <Link
                href={`/${locale}/mi-cuenta`}
                className={`flex items-center gap-3 px-4 py-3 rounded-2xl text-sm font-bold transition-colors ${
                  isAccountActive
                    ? 'bg-orange-50 text-orange-500'
                    : 'text-zinc-700 hover:bg-neutral-100'
                }`}
              >
                <User className="w-4 h-4 shrink-0" />
                <span>{t('myAccount')}</span>
              </Link>

              <Link
                href={`/${locale}/mis-pedidos`}
                className={`flex items-center gap-3 px-4 py-3 rounded-2xl text-sm font-bold transition-colors ${
                  isOrdersActive
                    ? 'bg-orange-50 text-orange-500'
                    : 'text-zinc-700 hover:bg-neutral-100'
                }`}
              >
                <Package className="w-4 h-4 shrink-0" />
                <span>{t('myOrders')}</span>
              </Link>
            </nav>
          </div>

          <div className="pt-8 mt-8">
            <form action={logout}>

              <input
                type="hidden"
                name="locale"
                value={locale}
              />

              <button   
              type="submit"
              className="w-full flex items-center gap-3 px-4 py-2.5 rounded-xl text-sm font-semibold text-zinc-700 hover:bg-neutral-100 transition-colors text-left"
              >
              <LogOut className="w-4 h-4 shrink-0" />
              <span>{t('logout')}</span>
              </button>

              </form>
          </div>
        </aside>

        {/* CONTENIDO DE LA PÁGINA */}
        <div className="lg:col-span-9">
          {children}
        </div>

      </div>
    </div>
  );
}
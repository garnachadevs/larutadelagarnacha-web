'use client';

import Image from 'next/image';
import React, { useState } from 'react';
import { motion, AnimatePresence, useScroll, useMotionValueEvent } from 'framer-motion';
import { Menu, X, User, Globe } from 'lucide-react';
import Link from 'next/link';
import { useTranslations, useLocale } from 'next-intl';
import { usePathname, useRouter } from 'next/navigation';
import { ShoppingBag } from 'lucide-react';
import { useCartStore } from '@/store/useCartStore';

export default function Header() {
  const openCart = useCartStore((state) => state.openCart);

  const totalItems = useCartStore((state) =>
    state.items.reduce((total, item) => total + item.quantity, 0)
  );
  const [isMobileMenuOpen, setIsMobileMenuOpen] = useState(false);
  const [isHidden, setIsHidden] = useState(false);

  const t = useTranslations('Header');
  const cartT = useTranslations('Cart');
  const locale = useLocale();
  const router = useRouter();
  const pathname = usePathname();

  const { scrollY } = useScroll();

  useMotionValueEvent(scrollY, "change", (latest) => {
    const previous = scrollY.getPrevious() || 0;
    if (latest > previous && latest > 100) {
      setIsHidden(true);
    } else {
      setIsHidden(false);
    }
  });

  const normalizedPath = pathname.replace(new RegExp(`^/${locale}`), '') || '/';

  const isActiveHref = (href: string) => {
    const cleanHref = href.replace(new RegExp(`^/${locale}`), '') || '/';
    if (cleanHref === '/') {
      return normalizedPath === '/';
    }
    return normalizedPath === cleanHref || normalizedPath.startsWith(`${cleanHref}/`);
  };

  const toggleLanguage = () => {
    const nextLocale = locale === 'es' ? 'en' : 'es';
    const newPath = pathname.replace(new RegExp(`^/${locale}`), `/${nextLocale}`);
    router.replace(newPath);
  };

  const leftLinks = [
    { label: t('inicio'), href: `/${locale}` },
    { label: t('tienda'), href: `/${locale}/tienda` },
  ];

  const rightLinks = [
    { label: t('tours'), href: `/${locale}/tours` },
    { label: t('notas'), href: `/${locale}/notas` },
  ];

  const accountHref = `/${locale}/mi-cuenta`;
  const allLinks = [...leftLinks, ...rightLinks, { label: t('cuenta'), href: accountHref }];

  return (
    <>
      <motion.header
        initial="visible"
        variants={{
          visible: { y: 0, opacity: 1 },
          hidden: { y: "-150%", opacity: 0 }
        }}
        animate={isHidden ? "hidden" : "visible"}
        transition={{ duration: 0.35, ease: "easeInOut" }}
        className="fixed top-6 inset-x-0 z-[100] flex justify-center pointer-events-none px-4"
      >
        <nav className="pointer-events-auto w-full max-w-4xl bg-orange-300 rounded-full px-6 py-3 flex items-center justify-between shadow-lg">

          <div className="md:hidden flex-1">
            <button
              onClick={() => setIsMobileMenuOpen(true)}
              className="text-[#1F2937] hover:text-black transition-colors"
            >
              <Menu className="w-6 h-6" />
            </button>
          </div>

          <div className="hidden md:flex flex-1 items-center justify-end gap-8 pr-8">
            {leftLinks.map((link) => {
              const active = isActiveHref(link.href);
              return (
                <Link
                  key={link.label}
                  href={link.href}
                  className={`relative py-1 transition-colors tracking-wide ${
                    active
                      ? 'font-bold text-black after:content-[""] after:block after:h-[2px] after:w-4 after:mx-auto after:mt-0.5 after:rounded-full after:bg-zinc-900/75'
                      : 'font-semibold text-[#1F2937] hover:text-white'
                  }`}
                >
                  {link.label}
                </Link>
              );
            })}
          </div>

          <Link href={`/${locale}`} className="flex-shrink-0 flex items-center justify-center hover:scale-105 transition-transform">
            <div className="relative w-40 h-10">
              <Image
                src="/brand/lrg_2.png"
                alt="La Ruta de la Garnacha"
                fill
                sizes="160px"
                preload
                className="object-contain"
  />
</div>
          </Link>

          {/* MENÚ MÓVIL: Selector de idioma */}
          <div className="md:hidden flex-1 flex justify-end">
            <button
              onClick={toggleLanguage}
              className="flex items-center gap-1 text-[#1F2937] hover:text-black transition-colors font-bold text-sm"
            >
              <Globe className="w-4 h-4" />
              {locale.toUpperCase()}
            </button>
          </div>

          <div className="hidden md:flex flex-1 items-center justify-start gap-6 pl-8">
            {rightLinks.map((link) => {
              const active = isActiveHref(link.href);
              return (
                <Link
                  key={link.label}
                  href={link.href}
                  className={`relative py-1 transition-colors tracking-wide ${
                    active
                      ? 'font-bold text-black after:content-[""] after:block after:h-[2px] after:w-4 after:mx-auto after:mt-0.5 after:rounded-full after:bg-zinc-900/75'
                      : 'font-semibold text-[#1F2937] hover:text-white'
                  }`}
                >
                  {link.label}
                </Link>
              );
            })}

            <Link
              href={accountHref}
              className={`relative p-1 transition-colors ml-2 ${
                isActiveHref(accountHref)
                  ? 'text-black after:content-[""] after:block after:h-[2px] after:w-3 after:mx-auto after:mt-0.5 after:rounded-full after:bg-zinc-900/75'
                  : 'text-[#1F2937] hover:text-white'
              }`}
              title={t('cuenta')}
            >
              <User className="w-5 h-5 stroke-[2.5]" />
            </Link>

            <div className="w-px h-4 bg-orange-400/50"></div>

            {/* ESCRITORIO: Selector de idioma dinámico que lee el local actual */}
            <button
              onClick={toggleLanguage}
              className="flex items-center gap-1.5 text-[#1F2937] hover:text-white transition-colors font-bold text-sm"
              title="Change Language / Cambiar Idioma"
            >
              <Globe className="w-4 h-4 stroke-[2.5]" />
              <span>{locale.toUpperCase()}</span>
            </button>
          </div>
          <button
            type="button"
            onClick={openCart}
            aria-label={cartT('open')}
            className="relative shrink-0 ml-3 p-2 text-zinc-900 hover:text-white transition-colors"
          >
            <ShoppingBag className="w-5 h-5" />

            {totalItems > 0 && (
              <span className="absolute -top-1 -right-1 min-w-5 h-5 px-1 rounded-full bg-zinc-900 text-white text-[10px] font-bold flex items-center justify-center">
                {totalItems}
              </span>
            )}
        </button>
        </nav>
      </motion.header>

      {/* MENÚ MÓVIL DESPLEGABLE */}
      <AnimatePresence>
        {isMobileMenuOpen && (
          <motion.div
            initial={{ opacity: 0, y: -20 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, y: -20 }}
            className="fixed inset-0 z-[110] bg-zinc-950/95 backdrop-blur-md flex flex-col p-6"
          >
            <div className="flex justify-between items-center w-full">
              <button
                onClick={toggleLanguage}
                className="flex items-center gap-2 text-white hover:text-orange-300 font-bold bg-white/5 px-4 py-2 rounded-full transition-colors"
              >
                <Globe className="w-5 h-5" />
                {locale === 'es' ? 'English' : 'Español'}
              </button>

              <button
                onClick={() => setIsMobileMenuOpen(false)}
                className="p-2 text-white hover:text-orange-300 bg-white/10 rounded-full"
              >
                <X className="w-6 h-6" />
              </button>
            </div>

            <div className="flex flex-col items-center justify-center flex-1 gap-8 text-2xl font-semibold">
              {allLinks.map((link) => {
                const active = isActiveHref(link.href);
                return (
                  <Link
                    key={link.label}
                    href={link.href}
                    onClick={() => setIsMobileMenuOpen(false)}
                    className={`transition-colors ${
                      active
                        ? 'text-orange-300 font-bold underline underline-offset-8 decoration-orange-300/70'
                        : 'text-white hover:text-orange-300'
                    }`}
                  >
                    {link.label}
                  </Link>
                );
              })}
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </>
  );
}
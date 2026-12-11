'use client';

import React, { useState, useRef, useEffect } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { useTranslations, useLocale } from 'next-intl';
import Link from 'next/link';
import {
  MessageCircle,
  X,
  ArrowLeft,
  UserCog,
  ShoppingBag,
  MapPin,
  Sparkles,
  ExternalLink,
  RotateCcw,
  ChevronRight,
} from 'lucide-react';

type Category = 'account' | 'store' | 'tours' | 'collab';
type ChatMessage = { sender: 'bot' | 'user'; key: string };

const SUB_OPTIONS: Record<Category, readonly string[]> = {
  account: ['acc-qr', 'acc-orders', 'acc-avatar', 'acc-login'],
  store: ['store-shipping', 'store-sizes', 'store-returns', 'store-payments'],
  tours: ['tours-kids', 'tours-pets', 'tours-routes', 'tours-private'],
  collab: ['collab-brands', 'collab-recommend', 'collab-agent'],
};
const CATEGORIES = [
  { step: 'account', icon: UserCog },
  { step: 'store', icon: ShoppingBag },
  { step: 'tours', icon: MapPin },
  { step: 'collab', icon: Sparkles },
] as const;
const INITIAL_MESSAGES: ChatMessage[] = [{ sender: 'bot', key: 'greeting' }];

export const HelpChat: React.FC = () => {
  const t = useTranslations('HelpChat');
  const locale = useLocale();
  const messagesEndRef = useRef<HTMLDivElement | null>(null);
  const [isOpen, setIsOpen] = useState(false);
  const [step, setStep] = useState<Category | null>(null);
  const [messages, setMessages] = useState<ChatMessage[]>(INITIAL_MESSAGES);

  useEffect(() => {
    if (isOpen) messagesEndRef.current?.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  }, [messages, step, isOpen, locale]);

  const appendExchange = (userKey: string, botKey: string) => {
    setMessages(prev => [...prev, { sender: 'user', key: userKey }, { sender: 'bot', key: botKey }]);
  };
  const openCategory = (category: Category) => {
    appendExchange(`categories.${category}.label`, `categories.${category}.intro`);
    setStep(category);
  };
  const reset = () => { setStep(null); setMessages(INITIAL_MESSAGES); };

  return (
    <div className="fixed bottom-5 right-5 z-50">
      <AnimatePresence>
        {isOpen && (
          <motion.div
            initial={{ opacity: 0, y: 16, scale: 0.96 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: 16, scale: 0.96 }}
            transition={{ duration: 0.2 }}
            className="mb-3 w-[min(350px,calc(100vw-2.5rem))] sm:w-[390px] rounded-2xl bg-white text-neutral-900 shadow-2xl border border-neutral-200 overflow-hidden flex flex-col h-[560px] max-h-[calc(100dvh-7rem)]"
          >
            {/* CABECERA NARANJA LIMPIA (SIN DATOS DEL USUARIO) */}
            <div className="bg-orange-500 text-white px-4 py-3.5 flex items-center justify-between shrink-0">
              <div className="flex items-center gap-2.5">
                <MessageCircle className="w-5 h-5 shrink-0" />
                <div>
                  <p className="font-black text-sm leading-tight">
                    {t('title')}
                  </p>
                  <p className="text-[11px] text-orange-100">
                    {t('subtitle')}
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setIsOpen(false)}
                aria-label={t('close')}
                className="p-1 rounded-lg hover:bg-orange-600 transition-colors cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            {/* CONVERSACIÓN + OPCIONES EN EL MISMO FLUJO */}
            <div className="p-4 space-y-3 overflow-y-auto flex-1 bg-neutral-50">
              {messages.map((msg, index) => (
                <div
                  key={`${index}-${msg.key}`}
                  className={`max-w-[86%] rounded-2xl px-3.5 py-2.5 text-xs sm:text-sm leading-relaxed shadow-xs ${
                    msg.sender === 'bot'
                      ? 'bg-white text-neutral-800 border border-neutral-200/80 mr-auto'
                      : 'bg-orange-500 text-white ml-auto font-medium'
                  }`}
                >
                  {t(msg.key)}
                </div>
              ))}

              <p className="text-[11px] text-neutral-500">{t('notice')}</p>

              {/* OPCIONES INLINE DEBAJO DE LA RESPUESTA DEL BOT */}
              {step === null && (
                <div className="pt-1 space-y-1.5">
                  <p className="text-[11px] font-bold uppercase tracking-wider text-neutral-400 px-1">
                    {t('chooseTopic')}
                  </p>
                  {CATEGORIES.map((cat) => {
                    const Icon = cat.icon;
                    return (
                      <button
                        key={cat.step}
                        type="button"
                        onClick={() =>
                          openCategory(cat.step)
                        }
                        className="w-full flex items-center justify-between gap-2 px-3.5 py-2.5 rounded-xl bg-white border border-neutral-200 hover:border-orange-500 hover:bg-orange-50/60 text-xs font-bold text-neutral-800 transition-all cursor-pointer text-left shadow-2xs"
                      >
                        <span className="flex items-center gap-2">
                          <Icon className="w-4 h-4 text-orange-500 shrink-0" />
                          <span>{t(`categories.${cat.step}.label`)}</span>
                        </span>
                        <ChevronRight className="w-4 h-4 text-neutral-400 shrink-0" />
                      </button>
                    );
                  })}
                </div>
              )}

              {step !== null && (
                <div className="pt-1 space-y-1.5">
                  <p className="text-[11px] font-bold uppercase tracking-wider text-neutral-400 px-1">
                    {t('questions')}
                  </p>
                  {SUB_OPTIONS[step].map((sub) => (
                    <button
                      key={sub}
                      type="button"
                      onClick={() => appendExchange(`faq.${sub}.label`, `faq.${sub}.reply`)}
                      className="w-full flex items-center justify-between gap-2 text-left px-3.5 py-2.5 rounded-xl bg-white border border-neutral-200 hover:border-orange-500 hover:bg-orange-50/60 text-xs font-semibold text-neutral-800 transition-all cursor-pointer shadow-2xs"
                    >
                      <span>{t(`faq.${sub}.label`)}</span>
                      <ChevronRight className="w-3.5 h-3.5 text-orange-500 shrink-0" />
                    </button>
                  ))}

                  {step === 'account' && (
                    <div className="flex flex-wrap gap-2">
                      <Link href={`/${locale}/mi-cuenta`} onClick={() => setIsOpen(false)} className="font-bold text-orange-700 text-xs">{t('viewAccount')}</Link>
                      <Link href={`/${locale}/mis-pedidos`} onClick={() => setIsOpen(false)} className="font-bold text-orange-700 text-xs">{t('viewOrders')}</Link>
                    </div>
                  )}
                  {step === 'store' && (
                    <Link href={`/${locale}/tienda`} onClick={() => setIsOpen(false)} className="block font-bold text-orange-700 text-xs">{t('viewStore')}</Link>
                  )}
                  {step === 'tours' && (
                    <Link
                      href={`/${locale}/tours`}
                      onClick={() => setIsOpen(false)}
                      className="w-full flex items-center justify-center gap-1.5 px-3.5 py-2.5 rounded-xl bg-orange-500 hover:bg-orange-600 text-white text-xs font-bold transition-colors mt-1"
                    >
                      <span>{t('viewTours')}</span>
                      <ExternalLink className="w-3.5 h-3.5" />
                    </Link>
                  )}
                </div>
              )}

              <div ref={messagesEndRef} />
            </div>

            {/* BARRA INFERIOR COMPACTA DE NAVEGACIÓN */}
              <div className="px-4 py-2.5 bg-white border-t border-neutral-200 flex items-center justify-between text-[11px] text-neutral-500 shrink-0">
                {step !== null ? (
                  <button
                    type="button"
                    onClick={() => setStep(null)}
                    className="inline-flex items-center gap-1 font-bold text-neutral-700 hover:text-orange-600 cursor-pointer"
                  >
                    <ArrowLeft className="w-3.5 h-3.5" />
                    <span>{t('allTopics')}</span>
                  </button>
                ) : (
                  <span className="text-neutral-400">
                    {t('selectAbove')}
                  </span>
                )}

                <button
                  type="button"
                  onClick={reset}
                  className="inline-flex items-center gap-1 font-semibold hover:text-orange-600 cursor-pointer"
                >
                  <RotateCcw className="w-3 h-3" />
                  <span>{t('reset')}</span>
                </button>
              </div>
          </motion.div>
        )}
      </AnimatePresence>

      {/* BOTÓN FLOTANTE */}
      <button
        type="button"
        onClick={() => setIsOpen((prev) => !prev)}
        aria-label={isOpen ? t('close') : t('open')}
        aria-expanded={isOpen}
        className="ml-auto flex items-center justify-center w-14 h-14 rounded-full bg-orange-500 hover:bg-orange-600 text-white shadow-xl transition-transform active:scale-95 cursor-pointer"
      >
        {isOpen ? (
          <X className="w-6 h-6" />
        ) : (
          <MessageCircle className="w-6 h-6" />
        )}
      </button>
    </div>
  );
};

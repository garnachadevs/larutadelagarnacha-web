'use client';

import React, { useState, useRef, useEffect } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { useTranslations, useLocale } from 'next-intl';
import Link from 'next/link';
import {
  MessageCircle,
  X,
  ArrowLeft,
  UserCheck,
  UserCog,
  ShoppingBag,
  MapPin,
  Sparkles,
  ExternalLink,
  RotateCcw,
  ChevronRight,
} from 'lucide-react';

interface ChatMessage {
  id: string;
  sender: 'bot' | 'user';
  text: string;
}

interface LeadInfo {
  name: string;
  email: string;
  phone: string;
}

type ChatStep =
  | 'lead_form'
  | 'main_menu'
  | 'account_menu'
  | 'store_menu'
  | 'tours_menu'
  | 'collab_menu';

interface SubOption {
  id: string;
  labelEs: string;
  labelEn: string;
  replyEs: string;
  replyEn: string;
}

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

const SUB_OPTIONS: Record<Exclude<ChatStep, 'lead_form' | 'main_menu'>, SubOption[]> = {
  account_menu: [
    {
      id: 'acc-qr',
      labelEs: 'Mis reservas y boletos QR',
      labelEn: 'My bookings & QR tickets',
      replyEs:
        'Tus boletos QR y folios de confirmación (ej. LRG-XXXX-MXN) llegan a tu correo al reservar y también puedes consultarlos en "Mi Cuenta" -> "Mis Pedidos".',
      replyEn:
        'Your QR tickets and confirmation folios (e.g., LRG-XXXX-MXN) are sent to your email upon booking and can also be viewed under "My Account" -> "My Orders".',
    },
    {
      id: 'acc-orders',
      labelEs: 'Historial de compras de merch',
      labelEn: 'Merch purchase history',
      replyEs:
        'En tu perfil dentro de "Mis Pedidos" puedes revisar el estatus (completado o pendiente) de todas tus compras de playeras y accesorios oficiales.',
      replyEn:
        'Inside your profile under "My Orders", you can check the status (completed or pending) of all your official t-shirt and merch purchases.',
    },
    {
      id: 'acc-avatar',
      labelEs: 'Personalizar mi Avatar o datos',
      labelEn: 'Customize my Avatar or profile',
      replyEs:
        'Entra a "Mi Cuenta" para editar tu teléfono, revisar tu correo registrado o darle clic a "Editar" en tu Garnachero para cambiar estilo, ropa y accesorios.',
      replyEn:
        'Go to "My Account" to update your phone number, review your email, or click "Edit" on your Garnachero avatar to customize hair, outfits, and accessories.',
    },
    {
      id: 'acc-login',
      labelEs: 'Problemas para acceder a mi cuenta',
      labelEn: 'Trouble signing into my account',
      replyEs:
        'Verifica que uses el mismo correo con el que realizaste tu compra o registro. Si olvidaste tu acceso, usa la recuperación en el botón de usuario del menú superior.',
      replyEn:
        'Make sure you sign in with the exact email used during registration or checkout. If you lost access, use the recovery option in the top user menu.',
    },
  ],
  store_menu: [
    {
      id: 'store-shipping',
      labelEs: 'Tiempos y costos de envío',
      labelEn: 'Shipping times & rates',
      replyEs:
        'Los envíos nacionales en México tardan de 3 a 5 días hábiles una vez confirmado tu pago. Recibirás tu número de guía en tu correo electrónico.',
      replyEn:
        'Domestic shipping across Mexico takes 3 to 5 business days after payment confirmation. Your tracking number will be sent directly to your email.',
    },
    {
      id: 'store-sizes',
      labelEs: 'Tallas y modelos oversize ($420 MXN)',
      labelEn: 'Oversize fit & models ($420 MXN)',
      replyEs:
        'Nuestras playeras oficiales (Letras Trompo, Santo Patrono y Sello Perdóname) tienen corte oversize holgado y están disponibles en tallas S, M, L y XL por $420 MXN.',
      replyEn:
        'Our official tees (Letras Trompo, Santo Patrono, and Sello Perdóname) feature a relaxed oversized fit and are available in sizes S, M, L, and XL for $420 MXN.',
    },
    {
      id: 'store-returns',
      labelEs: 'Cambios de talla y devoluciones',
      labelEn: 'Size exchanges & returns',
      replyEs:
        'Tienes hasta 7 días naturales después de recibir tu paquete para solicitar cambio de talla, siempre que la prenda esté nueva, sin lavar y con etiquetas.',
      replyEn:
        'You have up to 7 calendar days after delivery to request a size exchange, provided the garment is unworn, unwashed, and has original tags attached.',
    },
    {
      id: 'store-payments',
      labelEs: 'Métodos de pago disponibles',
      labelEn: 'Accepted payment methods',
      replyEs:
        'Aceptamos tarjetas de crédito y débito (Visa, Mastercard, AMEX) y pagos digitales seguros directamente en el checkout de la tienda oficial.',
      replyEn:
        'We accept major credit and debit cards (Visa, Mastercard, AMEX) as well as secure digital payments directly at checkout.',
    },
  ],
  tours_menu: [
    {
      id: 'tours-kids',
      labelEs: '¿Pueden ir niños o familias?',
      labelEn: 'Are tours kid & family friendly?',
      replyEs:
        '¡Sí! Nuestros recorridos son familiares. Ten en cuenta que caminamos alrededor de 4,000 pasos entre puestos callejeros y mercados, y cada asistente ocupa un lugar en la combi.',
      replyEn:
        'Yes! Our tours are family-friendly. Keep in mind we walk around 4,000 steps through street stalls and markets, and every attendee requires a reserved seat.',
    },
    {
      id: 'tours-pets',
      labelEs: '¿Los tours son Pet Friendly?',
      labelEn: 'Are the tours Pet Friendly?',
      replyEs:
        'Por higiene en mercados y transporte en nuestras combis y microbuses brandeados, los tours regulares no son pet friendly (salvo perros de asistencia acreditados o tours privados bajo solicitud).',
      replyEn:
        'Due to market hygiene rules and shared transport in our branded vans/microbuses, regular tours are not pet friendly (except certified service dogs or custom private tours on request).',
    },
    {
      id: 'tours-routes',
      labelEs: 'Rutas, precio ($1,550 MXN) y qué incluye',
      labelEn: 'Routes, pricing ($1,550 MXN) & inclusions',
      replyEs:
        'Tenemos 6 rutas (Centro Histórico, Tepito, Coyoacán, La Merced + Jamaica, Narvarte y Ultimate Taco Tour) por $1,550 MXN todo incluido: bebida en Torikami Café, ~8 degustaciones, transporte y Survival Kit.',
      replyEn:
        'We run 6 routes (Centro Histórico, Tepito, Coyoacán, La Merced + Jamaica, Narvarte, and Ultimate Taco Tour) at $1,550 MXN all-inclusive: welcome drink at Torikami Café, ~8 tastings, transport, and Survival Kit.',
    },
    {
      id: 'tours-private',
      labelEs: 'Tours privados, empresas y alergias',
      labelEn: 'Private tours, corporate & dietary needs',
      replyEs:
        'Armamos experiencias privadas para grupos de 7 o más personas y adaptamos paradas si avisas alergias con anticipación.',
      replyEn:
        'We organize private experiences for groups of 7+ and can adjust stops if you notify us of allergies in advance.',
    },
  ],
  collab_menu: [
    {
      id: 'collab-brands',
      labelEs: 'Patrocinios, marcas y eventos',
      labelEn: 'Sponsorships, brands & events',
      replyEs:
        'Para activaciones de marca, patrocinios en tours o eventos gastronómicos con Lalo Villar y el equipo de La Ruta, canalizamos tu propuesta con el área comercial.',
      replyEn:
        'For brand activations, tour sponsorships, or food events with Lalo Villar and the La Ruta team, we forward your proposal directly to our partnerships team.',
    },
    {
      id: 'collab-recommend',
      labelEs: 'Recomendar un puesto o joya de barrio',
      labelEn: 'Recommend a street food gem',
      replyEs:
        '¿Conoces unos tacos o garnachas legendarias? Déjanos el nombre del puesto, colonia y qué pedir en nuestras redes o notas para que el equipo lo tenga en el radar.',
      replyEn:
        'Know a legendary taco or street food spot? Share the stall name, neighborhood, and must-try dish via our social channels so our scouting team puts it on the radar.',
    },
    {
      id: 'collab-agent',
      labelEs: 'Seguimiento con un asesor',
      labelEn: 'Follow-up with a specialist',
      replyEs:
        'Un asesor de La Ruta de la Garnacha dará seguimiento puntual a tu solicitud a la brevedad.',
      replyEn:
        'A La Ruta de la Garnacha specialist will follow up on your request shortly.',
    },
  ],
};

export const HelpChat: React.FC = () => {
  const t = useTranslations('HelpChat');
  const locale = useLocale();
  const isEn = locale === 'en';
  const messagesEndRef = useRef<HTMLDivElement | null>(null);

  const safeText = (key: string, fallback: string) => {
    try {
      const val = t(key);
      return val && !val.includes('HelpChat.') ? val : fallback;
    } catch {
      return fallback;
    }
  };

  const [isOpen, setIsOpen] = useState(false);
  const [step, setStep] = useState<ChatStep>('lead_form');
  const [lead, setLead] = useState<LeadInfo>({
    name: '',
    email: '',
    phone: '',
  });
  const [formError, setFormError] = useState('');
  const [messages, setMessages] = useState<ChatMessage[]>([
    {
      id: 'welcome-1',
      sender: 'bot',
      text: safeText(
        'greeting',
        isEn ? "What's up! How can I help you?" : '¡Qué onda! ¿En qué te puedo ayudar?'
      ),
    },
  ]);

  useEffect(() => {
    if (isOpen) {
      messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' });
    }
  }, [messages, step, isOpen]);

  const appendExchange = (userText: string, botText: string) => {
    setMessages((prev) => [
      ...prev,
      { id: `u-${Date.now()}-${Math.random()}`, sender: 'user', text: userText },
      { id: `b-${Date.now()}-${Math.random()}`, sender: 'bot', text: botText },
    ]);
  };

  const handlePhoneChange = (rawValue: string) => {
    const digitsOnly = rawValue.replace(/\D/g, '').slice(0, 10);
    setLead((prev) => ({ ...prev, phone: digitsOnly }));
  };

  const handleLeadSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const cleanName = lead.name.trim();
    const cleanEmail = lead.email.trim().toLowerCase();
    const cleanPhone = lead.phone.replace(/\D/g, '');

    if (cleanName.length < 3) {
      setFormError(
        isEn
          ? 'Please enter your full name (at least 3 characters).'
          : 'Ingresa tu nombre completo (mínimo 3 caracteres).'
      );
      return;
    }

    if (!EMAIL_REGEX.test(cleanEmail)) {
      setFormError(
        isEn
          ? 'Enter a valid email with domain (e.g. name@example.com).'
          : 'Ingresa un correo válido con dominio (ej. nombre@ejemplo.com).'
      );
      return;
    }

    if (cleanPhone.length !== 10) {
      setFormError(
        isEn
          ? 'Phone number must be exactly 10 digits.'
          : 'El teléfono debe tener exactamente 10 dígitos.'
      );
      return;
    }

    const firstName = cleanName.split(' ')[0];
    setLead({ name: cleanName, email: cleanEmail, phone: cleanPhone });
    setFormError('');
    setStep('main_menu');
    setMessages((prev) => [
      ...prev,
      {
        id: `lead-${Date.now()}`,
        sender: 'bot',
        text: isEn
          ? `Awesome, ${firstName}! What can I help you with today?`
          : `¡Listo, ${firstName}! ¿Sobre qué tema te ayudo?`,
      },
    ]);
  };

  const openCategory = (
    nextStep: Exclude<ChatStep, 'lead_form' | 'main_menu'>,
    label: string,
    introEs: string,
    introEn: string
  ) => {
    appendExchange(label, isEn ? introEn : introEs);
    setStep(nextStep);
  };

  const handleSubOptionClick = (option: SubOption) => {
    appendExchange(
      isEn ? option.labelEn : option.labelEs,
      isEn ? option.replyEn : option.replyEs
    );
  };

  const mainCategories = [
    {
      step: 'account_menu' as const,
      icon: UserCog,
      label: isEn ? 'Account & Bookings' : 'Soporte de Cuenta y Perfil',
      introEs: 'Claro, elige qué necesitas revisar sobre tu cuenta, avatar o reservas:',
      introEn: 'Sure! Pick what you need help with regarding your account, avatar, or bookings:',
    },
    {
      step: 'store_menu' as const,
      icon: ShoppingBag,
      label: isEn ? 'Official Store & Shipping' : 'Tienda Oficial y Envíos',
      introEs: 'Con gusto te ayudo con la tienda oficial. Selecciona una consulta:',
      introEn: 'Happy to help with the official store. Choose a topic:',
    },
    {
      step: 'tours_menu' as const,
      icon: MapPin,
      label: isEn ? 'Guided Food Tours' : 'Tours Gastronómicos',
      introEs: 'Todo sobre Los Tours de la Garnacha en CDMX. ¿Qué quieres saber?',
      introEn: 'Everything about La Ruta Food Tours in CDMX. What would you like to know?',
    },
    {
      step: 'collab_menu' as const,
      icon: Sparkles,
      label: isEn ? 'Partnerships & Direct Contact' : 'Colaboraciones y Contacto',
      introEs: '¿Buscas colaborar con nosotros o dejar una recomendación? Elige una opción:',
      introEn: 'Looking to partner with us or suggest a spot? Pick an option:',
    },
  ];

  return (
    <div className="fixed bottom-5 right-5 z-50">
      <AnimatePresence>
        {isOpen && (
          <motion.div
            initial={{ opacity: 0, y: 16, scale: 0.96 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: 16, scale: 0.96 }}
            transition={{ duration: 0.2 }}
            className="mb-3 w-[350px] sm:w-[390px] rounded-2xl bg-white text-neutral-900 shadow-2xl border border-neutral-200 overflow-hidden flex flex-col h-[560px]"
          >
            {/* CABECERA NARANJA LIMPIA (SIN DATOS DEL USUARIO) */}
            <div className="bg-orange-500 text-white px-4 py-3.5 flex items-center justify-between shrink-0">
              <div className="flex items-center gap-2.5">
                <MessageCircle className="w-5 h-5 shrink-0" />
                <div>
                  <p className="font-black text-sm leading-tight">
                    {safeText('title', isEn ? 'Garnacha Support' : 'Ayuda Garnachera')}
                  </p>
                  <p className="text-[11px] text-orange-100">
                    {isEn ? 'Online · Instant answers' : 'En línea · Respuestas al instante'}
                  </p>
                </div>
              </div>
              <button
                type="button"
                onClick={() => setIsOpen(false)}
                aria-label="Close chat"
                className="p-1 rounded-lg hover:bg-orange-600 transition-colors cursor-pointer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            {/* CONVERSACIÓN + OPCIONES EN EL MISMO FLUJO */}
            <div className="p-4 space-y-3 overflow-y-auto flex-1 bg-neutral-50">
              {messages.map((msg) => (
                <div
                  key={msg.id}
                  className={`max-w-[86%] rounded-2xl px-3.5 py-2.5 text-xs sm:text-sm leading-relaxed shadow-xs ${
                    msg.sender === 'bot'
                      ? 'bg-white text-neutral-800 border border-neutral-200/80 mr-auto'
                      : 'bg-orange-500 text-white ml-auto font-medium'
                  }`}
                >
                  {msg.text}
                </div>
              ))}

              {/* FORMULARIO PREVIO */}
              {step === 'lead_form' && (
                <form
                  onSubmit={handleLeadSubmit}
                  noValidate
                  className="bg-white border border-neutral-200 rounded-2xl p-3.5 space-y-2.5 shadow-xs"
                >
                  <p className="text-xs font-bold text-neutral-700 flex items-center gap-1.5">
                    <UserCheck className="w-4 h-4 text-orange-500 shrink-0" />
                    <span>
                      {isEn
                        ? 'Before starting, please share your name, email, and 10-digit phone:'
                        : 'Antes de empezar, compárteme tu nombre, correo y teléfono a 10 dígitos:'}
                    </span>
                  </p>

                  <input
                    type="text"
                    value={lead.name}
                    onChange={(e) =>
                      setLead((prev) => ({ ...prev, name: e.target.value }))
                    }
                    placeholder={isEn ? 'Full name' : 'Nombre completo'}
                    className="w-full px-3 py-2 text-xs rounded-xl border border-neutral-300 focus:outline-none focus:border-orange-500"
                  />

                  <input
                    type="email"
                    value={lead.email}
                    onChange={(e) =>
                      setLead((prev) => ({ ...prev, email: e.target.value }))
                    }
                    placeholder={isEn ? 'you@example.com' : 'tu@ejemplo.com'}
                    className="w-full px-3 py-2 text-xs rounded-xl border border-neutral-300 focus:outline-none focus:border-orange-500"
                  />

                  <div>
                    <input
                      type="tel"
                      inputMode="numeric"
                      maxLength={10}
                      value={lead.phone}
                      onChange={(e) => handlePhoneChange(e.target.value)}
                      placeholder={
                        isEn
                          ? '10-digit phone (e.g. 5512345678)'
                          : 'Teléfono a 10 dígitos (ej. 5512345678)'
                      }
                      className="w-full px-3 py-2 text-xs rounded-xl border border-neutral-300 focus:outline-none focus:border-orange-500"
                    />
                    <p className="text-[10px] text-neutral-400 mt-1 text-right">
                      {lead.phone.length}/10
                    </p>
                  </div>

                  {formError && (
                    <p className="text-[11px] font-semibold text-red-600">
                      {formError}
                    </p>
                  )}

                  <button
                    type="submit"
                    className="w-full py-2.5 px-4 bg-orange-500 hover:bg-orange-600 text-white text-xs font-bold rounded-xl transition-colors cursor-pointer"
                  >
                    {isEn ? 'Continue to support' : 'Continuar al soporte'}
                  </button>
                </form>
              )}

              {/* OPCIONES INLINE DEBAJO DE LA RESPUESTA DEL BOT */}
              {step === 'main_menu' && (
                <div className="pt-1 space-y-1.5">
                  <p className="text-[11px] font-bold uppercase tracking-wider text-neutral-400 px-1">
                    {isEn ? 'Choose a topic' : 'Elige un tema'}
                  </p>
                  {mainCategories.map((cat) => {
                    const Icon = cat.icon;
                    return (
                      <button
                        key={cat.step}
                        type="button"
                        onClick={() =>
                          openCategory(cat.step, cat.label, cat.introEs, cat.introEn)
                        }
                        className="w-full flex items-center justify-between gap-2 px-3.5 py-2.5 rounded-xl bg-white border border-neutral-200 hover:border-orange-500 hover:bg-orange-50/60 text-xs font-bold text-neutral-800 transition-all cursor-pointer text-left shadow-2xs"
                      >
                        <span className="flex items-center gap-2">
                          <Icon className="w-4 h-4 text-orange-500 shrink-0" />
                          <span>{cat.label}</span>
                        </span>
                        <ChevronRight className="w-4 h-4 text-neutral-400 shrink-0" />
                      </button>
                    );
                  })}
                </div>
              )}

              {step !== 'lead_form' && step !== 'main_menu' && (
                <div className="pt-1 space-y-1.5">
                  <p className="text-[11px] font-bold uppercase tracking-wider text-neutral-400 px-1">
                    {isEn ? 'Frequent questions' : 'Preguntas frecuentes'}
                  </p>
                  {SUB_OPTIONS[step].map((sub) => (
                    <button
                      key={sub.id}
                      type="button"
                      onClick={() => handleSubOptionClick(sub)}
                      className="w-full flex items-center justify-between gap-2 text-left px-3.5 py-2.5 rounded-xl bg-white border border-neutral-200 hover:border-orange-500 hover:bg-orange-50/60 text-xs font-semibold text-neutral-800 transition-all cursor-pointer shadow-2xs"
                    >
                      <span>{isEn ? sub.labelEn : sub.labelEs}</span>
                      <ChevronRight className="w-3.5 h-3.5 text-orange-500 shrink-0" />
                    </button>
                  ))}

                  {step === 'tours_menu' && (
                    <Link
                      href={`/${locale}/tours`}
                      onClick={() => setIsOpen(false)}
                      className="w-full flex items-center justify-center gap-1.5 px-3.5 py-2.5 rounded-xl bg-orange-500 hover:bg-orange-600 text-white text-xs font-bold transition-colors mt-1"
                    >
                      <span>{isEn ? 'Explore & Book Tours' : 'Ver y Reservar Tours'}</span>
                      <ExternalLink className="w-3.5 h-3.5" />
                    </Link>
                  )}
                </div>
              )}

              <div ref={messagesEndRef} />
            </div>

            {/* BARRA INFERIOR COMPACTA DE NAVEGACIÓN */}
            {step !== 'lead_form' && (
              <div className="px-4 py-2.5 bg-white border-t border-neutral-200 flex items-center justify-between text-[11px] text-neutral-500 shrink-0">
                {step !== 'main_menu' ? (
                  <button
                    type="button"
                    onClick={() => setStep('main_menu')}
                    className="inline-flex items-center gap-1 font-bold text-neutral-700 hover:text-orange-600 cursor-pointer"
                  >
                    <ArrowLeft className="w-3.5 h-3.5" />
                    <span>{isEn ? 'All topics' : 'Menú principal'}</span>
                  </button>
                ) : (
                  <span className="text-neutral-400">
                    {isEn ? 'Select an option above' : 'Selecciona una opción arriba'}
                  </span>
                )}

                <button
                  type="button"
                  onClick={() => setStep('lead_form')}
                  className="inline-flex items-center gap-1 font-semibold hover:text-orange-600 cursor-pointer"
                >
                  <RotateCcw className="w-3 h-3" />
                  <span>{isEn ? 'Update contact' : 'Actualizar datos'}</span>
                </button>
              </div>
            )}
          </motion.div>
        )}
      </AnimatePresence>

      {/* BOTÓN FLOTANTE */}
      <button
        type="button"
        onClick={() => setIsOpen((prev) => !prev)}
        aria-label="Toggle chat"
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
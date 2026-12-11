import '@/app/globals.css';

import type { Metadata } from 'next';
import { Inter } from 'next/font/google';
import { NextIntlClientProvider } from 'next-intl';
import { getMessages } from 'next-intl/server';

// Importamos tus componentes globales
import Header from '@/components/layout/Header';
import { Footer } from '@/components/layout/Footer';
import { HelpChat } from '@/components/layout/HelpChat';
import { getShippingRule } from '@/lib/shipping-config';
import { GlobalCart } from '@/components/layout/GlobalCart';

const inter = Inter({ subsets: ['latin'] });

export const metadata: Metadata = {
  title: 'La Ruta de la Garnacha',
  description: 'Documentando la gastronomía callejera de México.',
};

export default async function RootLayout({
  children,
  params
}: {
  children: React.ReactNode;
  params: Promise<{ locale: string }>;
}) {
  // Abrimos la Promesa de params para obtener el idioma actual
  const { locale } = await params;
  
  // Cargamos los diccionarios (es.json o en.json)
  const [messages, shippingRule] = await Promise.all([getMessages(), getShippingRule()]);

  return (
    <html lang={locale}>
      <body className={inter.className}>
        {/* El proveedor envuelve todo para inyectar el idioma */}
        <NextIntlClientProvider messages={messages} locale={locale}>
          
          <Header />
          
          <main className="min-h-screen bg-white font-sans selection:bg-orange-500/30 selection:text-orange-900">
            {children}
          </main>
          
          <GlobalCart rule={shippingRule} />
          <HelpChat />
          <Footer />
          
        </NextIntlClientProvider>
      </body>
    </html>
  );
}
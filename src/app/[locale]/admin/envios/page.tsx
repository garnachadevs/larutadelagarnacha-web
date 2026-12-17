import Link from 'next/link';
import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from '../AdminShell';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

export default async function AdminDeliveryPage({ params }: { params: Promise<{ locale: string }> }) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  await requireAdminPanel(locale);
  const en = locale === 'en';
  const cards = [
    { method: 'domicilio', title: en ? 'Home delivery' : 'Envío a domicilio', description: en ? 'View orders for home delivery.' : 'Consulta los pedidos con envío a domicilio.' },
    { method: 'recogida_tour', title: en ? 'Tour pickup' : 'Recogida en tour', description: en ? 'View orders for pickup during a tour.' : 'Consulta los pedidos con recogida en tour.' },
  ];
  return (
    <AdminShell locale={locale} active="shipping">
      <div className="space-y-5">
        <header>
          <h1 className="text-3xl font-black text-zinc-900">{en ? 'Deliveries' : 'Envíos y entregas'}</h1>
          <p className="mt-2 text-sm text-zinc-600">{en ? 'Review orders by delivery method.' : 'Consulta los pedidos por método de entrega.'}</p>
        </header>
        <p className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950">
          {en ? 'Test environment. A test confirmation does not represent a real payment. Open a home delivery order to manage tracking manually.' : 'Entorno de prueba. Una confirmación de prueba no representa un cobro real. Abre el detalle de un pedido a domicilio para gestionar el seguimiento manual.'}
        </p>
        <div className="grid gap-4 sm:grid-cols-2">
          {cards.map(card => (
            <section key={card.method} className="rounded-2xl border border-zinc-200 bg-white p-6 shadow-sm">
              <h2 className="text-lg font-bold text-zinc-900">{card.title}</h2>
              <p className="mt-2 text-sm text-zinc-600">{card.description}</p>
              <Link href={`/${locale}/admin/pedidos?entrega=${card.method}`} className="mt-5 inline-flex rounded-xl bg-orange-600 px-4 py-2.5 text-sm font-bold text-white hover:bg-orange-700">
                {en ? 'View orders' : 'Ver pedidos'}
              </Link>
            </section>
          ))}
        </div>
      </div>
    </AdminShell>
  );
}

import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { requireAdminPanel } from '@/lib/admin-auth';
import { isOrderUuid } from '@/lib/admin-order-detail';
import { readShipment, stages } from '@/lib/admin-shipping';
import AdminShell from '../../AdminShell';
import ShippingForm from './ShippingForm';

export const dynamic = 'force-dynamic';

export default async function ShippingPage({params}:{params:Promise<{locale:string;orderId:string}>}) {
  const raw = await params;
  const locale = raw.locale === 'en' ? 'en' : 'es';
  const {supabase} = await requireAdminPanel(locale);
  if (!isOrderUuid(raw.orderId)) notFound();
  const id = raw.orderId.toLowerCase();
  const t = await getTranslations({locale,namespace:'AdminShipping'});
  const row = await readShipment(supabase,id);
  const current = row?.seguimiento;
  const stage = current?.estado ?? 'pendiente';
  const index = stages.indexOf(stage);
  const date = new Intl.DateTimeFormat(locale==='en'?'en-US':'es-MX',{
    timeZone:'America/Mexico_City',dateStyle:'medium',timeStyle:'short',
  });
  const card = 'space-y-4 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm';
  return <AdminShell locale={locale} active="shipping">
    <div className="min-w-0 space-y-5 text-zinc-900">
      <Link className="text-sm font-semibold" href={`/${locale}/admin/pedidos/${id}`}>← {t('back')}</Link>
      <h1 className="text-3xl font-black">{t('title')}</h1>
      <p className="break-all text-sm">{id}</p>
      <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-950">{t('test')}</p>
      {!row ? <p role="alert">{t('failed')}</p> : <>
        <section className={card}>
          <h2 className="text-lg font-bold">{t(stage)} · v{current?.version ?? 0}</h2>
          {stage==='entregado' || row.estado_pedido!=='confirmado_prueba'
            ? <p>{t(stage==='entregado'?'final':'locked')}</p>
            : <ShippingForm key={current?.version ?? 0} locale={locale} id={id} version={current?.version ?? 0}
                options={stages.slice(index,index+2)} carrier={current?.paqueteria ?? ''} guide={current?.guia ?? ''} />}
        </section>
        <section className={card}>
          <h2 className="font-bold">{t('history')}</h2>
          {!row.historial.length && <p>{t('empty')}</p>}
          {row.historial.map(h=><article key={h.version} className="border-t border-zinc-200 pt-3 text-sm">
            <strong>v{h.version} · {t(h.estado_nuevo)}</strong> · {date.format(new Date(h.fecha))}
            {h.guia && <p className="mt-1 break-all">{h.paqueteria} · {h.guia}</p>}
          </article>)}
        </section>
      </>}
    </div>
  </AdminShell>;
}

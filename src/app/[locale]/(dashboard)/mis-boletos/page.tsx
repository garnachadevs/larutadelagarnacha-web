import Link from 'next/link';
import { getTranslations } from 'next-intl/server';
import { notFound, redirect } from 'next/navigation';
import {
  Ticket,
  CalendarDays,
  Clock,
  ShieldCheck,
  AlertCircle,
  ArrowLeft,
  CheckCircle2,
} from 'lucide-react';

import { createClient } from '@/utils/supabase/server';
import { isLocalAuthTest } from '@/lib/auth-captcha';
import AccessQRCode from '@/components/tickets/AccessQRCode';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<{ pedido?: string | string[] }>;
}

interface Boleto {
  boleto_id: string;
  pedido_id: string;
  sesion_tour_id: string;
  numero: number;
  cantidad: number;
  nombre_es: string;
  nombre_en: string | null;
  fecha_inicio: string;
  fecha_fin: string;
  estado: 'activo' | 'usado' | 'cancelado';
  acceso_habilitado: boolean;
  codigo_qr: string | null;
  fecha_emision: string;
  fecha_validacion: string | null;
}

const UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export default async function MisBoletosPage({
  params,
  searchParams,
}: Props) {
  // Esta primera version solo funciona en el entorno local.
  if (!isLocalAuthTest()) notFound();

  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const isEn = locale === 'en';

  const { pedido } = await searchParams;

  const supabase = await createClient();

  const { data: auth, error: authError } =
    await supabase.auth.getUser();

  if (authError || !auth.user) {
    redirect(`/${locale}/login`);
  }

  const basePath = `/${locale}/mis-boletos`;

  const t = await getTranslations({ locale, namespace: 'Tickets' });

  const dateFormatter = new Intl.DateTimeFormat(
    isEn ? 'en-US' : 'es-MX',
    {
      dateStyle: 'long',
      timeZone: 'America/Mexico_City',
    }
  );

  const timeFormatter = new Intl.DateTimeFormat(
    isEn ? 'en-US' : 'es-MX',
    {
      hour: 'numeric',
      minute: '2-digit',
      timeZone: 'America/Mexico_City',
    }
  );

  if (
    pedido !== undefined &&
    (typeof pedido !== 'string' || !UUID.test(pedido))
  ) {
    notFound();
  }

  // Listado de pedidos propios que contienen tours.
  // No se consultan codigos QR en esta vista.

  if (!pedido) {
    const { data: orders, error } = await supabase
      .from('pedidos')
      .select('id, fecha_creacion, pedido_items!inner(tipo)')
      .eq('usuario_id', auth.user.id)
      .eq('estado', 'confirmado_prueba')
      .eq('pedido_items.tipo', 'tour')
      .order('fecha_creacion', { ascending: false })
      .limit(30);

    return (
      <section className="space-y-6">
        <div>
          <h1 className="text-3xl font-black text-zinc-900">
            {t('title')}
          </h1>
          <p className="mt-2 text-sm text-zinc-500">
            {t('subtitle')}
          </p>
        </div>

        <div className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">
          {t('test')}
        </div>

        {error ? (
          <p role="alert" className="text-red-700">
            {t('error')}
          </p>
        ) : !orders?.length ? (
          <div className="rounded-2xl border bg-white p-8 text-center text-zinc-500">
            <Ticket className="mx-auto mb-3 h-10 w-10" />
            {t('empty')}
          </div>
        ) : (
          <div className="grid gap-4">
            {orders.map((order) => (
              <article
                key={order.id}
                className="flex flex-wrap items-center justify-between gap-4 rounded-2xl border border-zinc-200 bg-white p-5"
              >
                <div>
                  <p className="font-bold text-zinc-900">
                    {t('reference', { id: order.id.slice(0, 8).toUpperCase() })}
                  </p>
                  <p className="text-sm text-zinc-500">
                    {dateFormatter.format(
                      new Date(order.fecha_creacion)
                    )}
                  </p>
                </div>

                <Link
                  prefetch={false}
                  href={`${basePath}?pedido=${order.id}`}
                  className="rounded-xl bg-orange-500 px-5 py-3 text-sm font-bold text-white hover:bg-orange-600"
                >
                  {t('view')}
                </Link>
              </article>
            ))}
          </div>
        )}

        <Link
          href={`/${locale}/mis-pedidos`}
          className="inline-flex text-sm font-bold text-orange-600"
        >
          {t('orders')}
        </Link>
      </section>
    );
  }

  // Consulta privada. El RPC comprueba auth.uid()
  // y la elegibilidad financiera de cada boleto.

  const { data, error } = await supabase.rpc(
    'mis_boletos_tour_prueba',
    { p_pedido_id: pedido }
  );

  const boletos = (data ?? []) as Boleto[];

  return (
    <section className="space-y-6">
      <Link
        href={basePath}
        prefetch={false}
        className="inline-flex items-center gap-2 text-sm font-bold text-orange-600"
      >
        <ArrowLeft className="h-4 w-4" />
        {t('back')}
      </Link>

      <div>
        <h1 className="text-3xl font-black text-zinc-900">
          {t('title')}
        </h1>
        <p className="mt-2 text-sm text-zinc-500">
          {t('reference', { id: pedido.slice(0, 8).toUpperCase() })}
        </p>
      </div>

      <div className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">
        {t('test')}
      </div>

      {error ? (
        <p role="alert" className="text-red-700">
          {t('error')}
        </p>
      ) : boletos.length === 0 ? (
        <div className="rounded-2xl border bg-white p-8 text-center text-zinc-500">
          {t('empty')}
        </div>
      ) : (
        <div className="grid gap-6 lg:grid-cols-2">
          {boletos.map((boleto) => {
            const showQR =
              boleto.estado === 'activo' &&
              boleto.acceso_habilitado === true &&
              typeof boleto.codigo_qr === 'string' &&
              /^[0-9a-f]{64}$/.test(boleto.codigo_qr);

            const inicio = new Date(boleto.fecha_inicio);

            return (
              <article
                key={boleto.boleto_id}
                className="overflow-hidden rounded-3xl border border-zinc-200 bg-white shadow-sm"
              >
                <header className="space-y-4 bg-zinc-950 p-6 text-white">
                  <p className="text-xs font-black uppercase tracking-widest text-orange-400">
                    {t('ticketNumber', { number: boleto.numero, total: boleto.cantidad })}
                  </p>

                  <h2 className="text-2xl font-black">
                    {isEn
                      ? boleto.nombre_en || boleto.nombre_es
                      : boleto.nombre_es}
                  </h2>

                  <div className="flex items-center gap-2 text-sm text-zinc-300">
                    <CalendarDays className="h-4 w-4 text-orange-400" />
                    {dateFormatter.format(inicio)}
                  </div>

                  <div className="flex items-center gap-2 text-sm text-zinc-300">
                    <Clock className="h-4 w-4 text-orange-400" />
                    {t('localTime', { time: timeFormatter.format(inicio) })}
                  </div>
                </header>

                <div className="flex flex-col items-center gap-4 p-6 text-center">
                  {showQR ? (
                    <>
                      <AccessQRCode
                        code={boleto.codigo_qr!}
                        label={t('ticketLabel', { number: boleto.numero })}
                      />

                      <p className="flex items-center gap-2 font-bold text-green-700">
                        <CheckCircle2 className="h-5 w-5" />
                        {t('active')}
                      </p>

                      <p className="text-sm text-zinc-500">
                        {t('person')}
                      </p>

                      <p className="flex items-center gap-2 text-xs text-zinc-500">
                        <ShieldCheck className="h-4 w-4" />
                        {t('private')}
                      </p>
                    </>
                  ) : (
                    <div className="space-y-3 py-8">
                      <AlertCircle className="mx-auto h-10 w-10 text-zinc-400" />

                      <p className="font-bold text-zinc-700">
                        {boleto.estado === 'usado'
                          ? t('used')
                          : boleto.estado === 'cancelado'
                            ? t('cancelled')
                            : t('unavailable')}
                      </p>

                      {boleto.fecha_validacion && (
                        <p className="text-sm text-zinc-500">
                          {dateFormatter.format(
                            new Date(boleto.fecha_validacion)
                          )}
                          {' · '}
                          {timeFormatter.format(
                            new Date(boleto.fecha_validacion)
                          )}
                        </p>
                      )}
                    </div>
                  )}
                </div>
              </article>
            );
          })}
        </div>
      )}
    </section>
  );
}

import Link from 'next/link';
import { notFound } from 'next/navigation';
import { requireAdminPanel } from '@/lib/admin-auth';
import { isOrderUuid } from '@/lib/admin-order-detail';
import AdminShell from '../AdminShell';

export const dynamic = 'force-dynamic';

type Session = {
  id:string; nombre_es:string; nombre_en:string|null; estado:string;
  fecha_inicio:string; fecha_fin:string; emitidos:number; asistencias:number;
  activos:number; cancelados:number;
};
type Entry = { boleto_id:string; numero:number; fecha_validacion:string; validado_por:string };
type Params = Record<string,string|string[]|undefined>;
const size = 25;
const count = (n:number) => Number.isSafeInteger(n) && n>=0;
const dateOk = (s:string) => typeof s==='string' && Number.isFinite(Date.parse(s));
const card = 'rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm';
const button = 'inline-flex rounded-xl border border-zinc-200 bg-white px-4 py-2 text-sm font-bold hover:bg-zinc-50';

function pageNumber(value: Params[string]) {
  if (value===undefined) return 1;
  if (typeof value!=='string' || !/^[1-9][0-9]{0,4}$/.test(value) || Number(value)>40001) notFound();
  return Number(value);
}

export default async function Attendance({params,searchParams}:{
  params:Promise<{locale:string}>; searchParams:Promise<Params>;
}) {
  const en = (await params).locale==='en';
  const locale = en?'en':'es';
  const {supabase} = await requireAdminPanel(locale);
  const q = await searchParams;
  const id = q.sesion;
  if (id!==undefined && !isOrderUuid(id)) notFound();
  const page = pageNumber(q.pagina);
  const origin = pageNumber(q.origen);
  const base = `/${locale}/admin/asistencias`;
  const url = (n:number) => `${base}?pagina=${n}${id?`&sesion=${id}&origen=${origin}`:''}`;
  const {data,error} = await supabase.rpc('consultar_asistencias_admin',{
    p_sesion:id??null,p_limite:size,p_offset:(page-1)*size,
  });
  if (error?.code==='42501' || (!error && id && data===null)) notFound();
  const sessions:Session[] = id ? [] : data?.sesiones;
  const entries:Entry[] = id ? data?.accesos : [];
  const total:number = data?.total;
  const valid = !error && count(total) && (!id || data?.sesion_id===id.toLowerCase()) &&
    Array.isArray(sessions) && sessions.every(s=>s && isOrderUuid(s.id) &&
      typeof s.nombre_es==='string' && (typeof s.nombre_en==='string'||s.nombre_en===null) &&
      typeof s.estado==='string' && dateOk(s.fecha_inicio) && dateOk(s.fecha_fin) &&
      [s.emitidos,s.asistencias,s.activos,s.cancelados].every(count) &&
      s.emitidos===s.asistencias+s.activos+s.cancelados) &&
    Array.isArray(entries) && entries.every(a=>a && isOrderUuid(a.boleto_id) &&
      isOrderUuid(a.validado_por) && count(a.numero) && dateOk(a.fecha_validacion));
  const date = new Intl.DateTimeFormat(en?'en-US':'es-MX',{
    timeZone:'America/Mexico_City',dateStyle:'medium',timeStyle:'short',
  });
  const labels = en?['Issued','Checked in','Active','Cancelled']:['Emitidos','Asistencias','Activos','Cancelados'];
  return <AdminShell locale={locale} active="attendance">
    <div className="min-w-0 space-y-5 text-zinc-900">
      {id && <Link className={button} href={`${base}?pagina=${origin}`}>← {en?'Sessions':'Sesiones'}</Link>}
      <h1 className="text-3xl font-black">{id?(en?'Check-in history':'Historial de accesos'):(en?'Attendance':'Asistencias')}</h1>
      {id && <p className="break-all text-sm">{en?'Session':'Sesión'} · {id}</p>}
      <p className="text-sm text-zinc-600">{en?'Test tickets · Read only · Mexico City time':'Boletos de prueba · Solo lectura · Hora de Ciudad de México'}</p>
      {!valid ? <p role="alert" className="text-red-800">{en?'Could not load attendance.':'No se pudieron consultar las asistencias.'}</p> : <>
        <p className="font-semibold">{id?(en?'Check-ins':'Accesos'):(en?'Sessions':'Sesiones')} · {total}</p>
        {sessions.map(s=>{
          const cancelled = s.estado==='cancelada';
          const status = cancelled ? (en?'Cancelled':'Cancelada') :
            s.estado==='programada' ? (en?'Scheduled':'Programada') : s.estado;
          return <article key={s.id} className={card}>
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h2 className="text-lg font-bold">{en && s.nombre_en || s.nombre_es}</h2>
              <span className={cancelled?'text-sm text-red-800':'text-sm text-zinc-600'}>{status}</span>
            </div>
            <p className="mt-1 text-sm text-zinc-600">{date.format(new Date(s.fecha_inicio))} – {date.format(new Date(s.fecha_fin))}</p>
            <dl className="my-4 grid grid-cols-2 gap-3 rounded-xl bg-zinc-50 p-4 sm:grid-cols-4">
              {[s.emitidos,s.asistencias,s.activos,s.cancelados].map((n,i)=>
                <div key={labels[i]}><dt className="text-xs text-zinc-600">{labels[i]}</dt>
                  <dd className="text-xl font-bold">{n}</dd></div>)}
            </dl>
            <Link prefetch={false} className="inline-flex rounded-xl bg-orange-700 px-4 py-2 text-sm font-bold text-white hover:bg-orange-800"
              href={`${base}?sesion=${s.id}&origen=${page}`}>{en?'View check-ins':'Ver accesos'} →</Link>
          </article>;
        })}
        {entries.map(a=><article key={a.boleto_id} className={card}>
          <h2 className="font-bold">{en?'Ticket':'Boleto'} #{a.numero} · {date.format(new Date(a.fecha_validacion))}</h2>
          <p className="mt-2 break-all text-sm">{en?'Ticket ID':'ID del boleto'} · {a.boleto_id}</p>
          <p className="mt-1 break-all text-sm">{en?'Validated by (ID)':'Validó (ID)'} · {a.validado_por}</p>
        </article>)}
        {!entries.length && !sessions.length && <p className={card}>{total===0 && id ?
          (en?'No check-ins yet.':'Todavía no hay accesos registrados.') :
          (en?'No results on this page.':'Sin resultados en esta página.')}</p>}
        <nav className="flex flex-wrap items-center gap-3">
          {page>1 && <Link className={button} href={url(1)}>{en?'First':'Primera'}</Link>}
          {page>1 && <Link className={button} href={url(page-1)}>{en?'Previous':'Anterior'}</Link>}
          <span>{en?'Page':'Página'} {page}</span>
          {page*size<total && page<40001 && <Link className={button} href={url(page+1)}>{en?'Next':'Siguiente'}</Link>}
        </nav>
      </>}
    </div>
  </AdminShell>;
}

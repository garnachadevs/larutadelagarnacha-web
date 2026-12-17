'use client';

import { useActionState, useState } from 'react';
import { useTranslations } from 'next-intl';
import { saveShipment } from '@/app/actions/admin-shipping';

export default function ShippingForm({locale,id,version,options,carrier,guide}: {
  locale:string; id:string; version:number; options:string[]; carrier:string; guide:string;
}) {
  const t = useTranslations('AdminShipping');
  const [error,action,pending] = useActionState(saveShipment.bind(null,locale,id,version),null);
  const [stage,setStage] = useState(options[0]);
  const [company,setCompany] = useState(carrier);
  const [number,setNumber] = useState(guide);
  const final = stage === 'entregado';
  const changed = company.trim() !== carrier || number.trim() !== guide;
  const input = 'mt-2 block w-full rounded-xl border border-zinc-300 bg-white p-3 text-zinc-900 focus:outline-orange-500';
  return <form action={action}>
    <fieldset disabled={pending || error === 'stale'} className="grid gap-4 text-sm font-semibold sm:grid-cols-2">
      <label className="sm:col-span-2">{t('status')}
        <select className={input} name="stage" value={stage} onChange={e=>setStage(e.target.value)}>
          {options.map(s=><option key={s} value={s} disabled={s==='entregado' && changed}>{t(s)}</option>)}
        </select>
      </label>
      <label>{t('carrier')}<input className={input} name="carrier" maxLength={100} readOnly={final}
        value={company} onChange={e=>setCompany(e.target.value)} required={stage==='enviado' || !!number.trim()} /></label>
      <label>{t('guide')}<input className={input} name="guide" maxLength={120} readOnly={final}
        value={number} onChange={e=>setNumber(e.target.value)} required={stage==='enviado' || !!company.trim()} /></label>
      {final ? <label className="rounded-xl bg-amber-50 p-4 text-amber-950 sm:col-span-2">
        <input type="checkbox" name="confirm" value="yes" required /> {t('confirm')}</label> :
        <p className="font-normal text-zinc-600 sm:col-span-2">{t('hint')}</p>}
      <button disabled={!changed && stage===options[0]} className="w-fit rounded-xl bg-orange-700 px-5 py-3 text-white disabled:opacity-50">
        {t(pending?'saving':'save')}
      </button>
    </fieldset>
    {error && <p role="alert" className="mt-4 text-red-800">{t(error)}{' '}
      <button type="button" className="underline" onClick={()=>window.location.reload()}>{t('reload')}</button></p>}
  </form>;
}

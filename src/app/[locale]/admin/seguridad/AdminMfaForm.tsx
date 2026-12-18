'use client';

import { useState } from 'react';
import Link from 'next/link';
import { useTranslations } from 'next-intl';
import { QRCodeSVG } from 'qrcode.react';
import { discardPendingAdminTotp, enrollAdminTotp, verifyAdminTotp } from '@/app/actions/admin-mfa';

type ErrorCode = 'unavailable' | 'invalid' | 'existing' | 'verificationFailed';
type Props = {
  locale: string;
  aal: 'aal1' | 'aal2';
  approvedSession: boolean;
  verified: string[];
  pending: string[];
  hasOtherFactor: boolean;
};

export default function AdminMfaForm({ locale, aal, approvedSession, verified, pending, hasOtherFactor }: Props) {
  const t = useTranslations('AdminMfa');
  const [enrollment, setEnrollment] = useState<{ id: string; uri: string } | null>(null);
  const [selected, setSelected] = useState(verified[0] ?? pending[0] ?? '');
  const [code, setCode] = useState('');
  const [error, setError] = useState<ErrorCode | null>(null);
  const [busy, setBusy] = useState(false);
  const [refreshing, setRefreshing] = useState(false);

  const ids = verified.length ? verified : enrollment ? [enrollment.id] : pending;
  const factorId = enrollment?.id ?? selected;
  const active = aal === 'aal2' && verified.length > 0 && approvedSession;
  const blocked = busy || refreshing;

  async function start() {
    if (blocked) return;
    setBusy(true); setError(null);
    try {
      const result = await enrollAdminTotp(locale);
      if (!result.ok) { setError(result.error); return; }
      setEnrollment({ id: result.id, uri: result.uri });
      setSelected(result.id);
    } catch { setError('unavailable'); }
    finally { setBusy(false); }
  }

  async function verify() {
    if (blocked || !/^\d{6}$/.test(code)) return;
    setBusy(true); setError(null);
    try {
      const result = await verifyAdminTotp(locale, factorId, code);
      setCode('');
      if (!result.ok) { setError(result.error); return; }
      setEnrollment(null);
      setRefreshing(true);
      window.location.replace('/' + locale + '/admin/seguridad');
    } catch { setError('unavailable'); setCode(''); }
    finally { setBusy(false); }
  }

  async function discard() {
    if (blocked) return;
    setBusy(true); setError(null);
    try {
      const result = await discardPendingAdminTotp(locale, factorId);
      if (!result.ok) { setError(result.error); return; }
      setEnrollment(null); setCode(''); setSelected('');
      // If this pending factor originated in the current component, its
      // server-rendered key may not change. Let a fresh visit reset all state.
      window.location.replace('/' + locale + '/admin/seguridad');
    } catch { setError('unavailable'); }
    finally { setBusy(false); }
  }

  return (
    <section className="space-y-5 rounded-2xl border border-zinc-200 bg-white p-6 shadow-sm">
      <h2 className="text-xl font-bold text-zinc-900">{t('authenticator')}</h2>
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <span className="rounded-full bg-zinc-100 px-3 py-1 font-semibold text-zinc-800">{verified.length ? t('registered') : t('notRegistered')}</span>
        <span className={active ? 'rounded-full bg-green-50 px-3 py-1 font-semibold text-green-900' : 'rounded-full bg-zinc-100 px-3 py-1 font-semibold text-zinc-800'}>{active ? t('verifiedSession') : aal === 'aal2' ? t('unapprovedSession') : t('passwordSession')}</span>
      </div>
      {aal === 'aal2' && !active && <p role="alert" className="rounded-xl bg-amber-50 p-3 text-sm text-amber-950">{t('approvalRequired')}</p>}
      {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-900">{t(error)}</p>}
      {refreshing ? (
        <div role="status" className="space-y-3 text-sm text-zinc-700">
          <p>{t('checkingSession')}</p>
          <button type="button" className="rounded-xl border px-4 py-2.5" onClick={() => window.location.reload()}>{t('reload')}</button>
        </div>
      ) : active ? (
        <div className="space-y-4">
          <p className="text-sm text-zinc-700">{t('complete')}</p>
          <Link href={`/${locale}/admin`} className="inline-flex rounded-xl bg-orange-600 px-4 py-2.5 font-bold text-white">{t('continue')}</Link>
        </div>
      ) : hasOtherFactor && !verified.length ? (
        <p role="alert" className="text-sm text-red-900">{t('existing')}</p>
      ) : aal !== 'aal1' && !verified.length ? (
        <p role="alert" className="text-sm text-red-900">{t('signInAgain')}</p>
      ) : !ids.length ? (
        <div className="space-y-4">
          <p className="text-sm text-zinc-700">{t('setupHelp')}</p>
          <button type="button" disabled={blocked} onClick={() => void start()} className="rounded-xl bg-orange-600 px-4 py-2.5 font-bold text-white disabled:opacity-50">{t('start')}</button>
        </div>
      ) : (
        <div className="space-y-4">
          {enrollment ? (
            <div className="space-y-3">
              <p className="text-sm text-zinc-700">{t('scan')}</p>
              <div className="inline-flex rounded-xl border bg-white p-3">
                <QRCodeSVG value={enrollment.uri} size={224} level="M" marginSize={4} title={t('qrLabel')} className="h-auto max-w-full" />
              </div>
              <p className="text-sm font-semibold text-amber-900">{t('secretWarning')}</p>
            </div>
          ) : <p className="text-sm text-zinc-700">{verified.length ? t('verifyHelp') : t('pendingHelp')}</p>}
          <form className="max-w-sm space-y-3" onSubmit={event => { event.preventDefault(); void verify(); }}>
            {ids.length > 1 && (
              <label className="block text-sm font-semibold text-zinc-800">{t('factor')}
                <select value={selected} onChange={event => { setSelected(event.target.value); setCode(''); }} disabled={blocked} className="mt-1 block w-full rounded-xl border p-3">
                  {ids.map((id, index) => <option key={id} value={id}>{t('factorNumber', { number: index + 1 })}</option>)}
                </select>
              </label>
            )}
            <label className="block text-sm font-semibold text-zinc-800">{t('code')}
              <input value={code} onChange={event => setCode(event.target.value.replace(/[^0-9]/g, '').slice(0, 6))}
                type="text" inputMode="numeric" autoComplete="one-time-code" maxLength={6} pattern="[0-9]{6}" required disabled={blocked}
                className="mt-1 block w-full rounded-xl border border-zinc-300 px-4 py-3 text-lg tracking-widest" />
            </label>
            <button type="submit" disabled={blocked || code.length !== 6} className="rounded-xl bg-orange-600 px-4 py-2.5 font-bold text-white disabled:opacity-50">{t('verify')}</button>
          </form>
          {!verified.length && !hasOtherFactor && aal === 'aal1' && (
            <button type="button" disabled={blocked} onClick={() => { if (window.confirm(t('discardConfirm'))) void discard(); }} className="rounded-xl border border-zinc-300 px-4 py-2.5 text-sm font-semibold text-zinc-700 disabled:opacity-50">{t('discard')}</button>
          )}
        </div>
      )}
      {busy && <p role="status" className="text-sm text-zinc-600">{t('working')}</p>}
    </section>
  );
}

'use client';

import { useActionState, useState } from 'react';
import { useTranslations } from 'next-intl';
import {
  registerAdminStaff,
  changeAdminStaffAccess,
  type StaffFormState,
} from '@/app/actions/admin-tour-staff';

const initialState: StaffFormState = { status: 'idle' };
const inputClass = 'w-full rounded-xl border border-zinc-200 bg-white px-4 py-3 text-sm text-zinc-900 focus:border-orange-500 focus:outline-none focus:ring-2 focus:ring-orange-100';
const primary = 'rounded-xl bg-orange-600 px-4 py-3 text-sm font-bold text-white hover:bg-orange-700 disabled:opacity-50';
const neutral = 'rounded-xl border border-zinc-200 px-4 py-2 text-sm font-bold text-zinc-700 hover:bg-zinc-50 disabled:opacity-50';
const danger = 'rounded-xl border border-red-200 px-4 py-2 text-sm font-bold text-red-700 hover:bg-red-50 disabled:opacity-50';

function FormError({ state }: { state: StaffFormState }) {
  const t = useTranslations('AdminStaff');
  if (state.status === 'idle') return null;
  return (
    <p role="alert" className="rounded-xl border border-red-200 bg-red-50 p-3 text-sm text-red-800">
      {t(state.status)}
    </p>
  );
}

export function RegisterStaffForm({ locale }: { locale: string }) {
  const t = useTranslations('AdminStaff');
  const [state, action, pending] = useActionState(registerAdminStaff, initialState);
  const [email, setEmail] = useState('');
  return (
    <form action={action} className="space-y-4 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6">
      <h2 className="text-lg font-black text-zinc-900">{t('registerTitle')}</h2>
      <p className="text-sm text-zinc-600">{t('registerHelp')}</p>
      <FormError state={state} />
      <input type="hidden" name="locale" value={locale} />
      <div className="flex flex-col items-end gap-3 sm:flex-row">
        <label className="w-full flex-1 space-y-2 text-sm font-bold text-zinc-800">
          <span>{t('email')}</span>
          <input name="email" type="email" autoComplete="off" maxLength={254} required
            value={email} onChange={e => setEmail(e.target.value)}
            disabled={pending} className={inputClass} />
        </label>
        <button type="submit" disabled={pending} className={primary}>
          {pending ? t('saving') : t('register')}
        </button>
      </div>
    </form>
  );
}

interface Option {
  id: string;
  label: string;
}

export function AssignSessionForm({
  locale, userId, options,
}: { locale: string; userId: string; options: Option[] }) {
  const t = useTranslations('AdminStaff');
  const [state, action, pending] = useActionState(changeAdminStaffAccess, initialState);
  if (!options.length) return <p className="text-sm text-zinc-500">{t('noAssignable')}</p>;
  return (
    <form action={action} className="space-y-3">
      <FormError state={state} />
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="user_id" value={userId} />
      <input type="hidden" name="kind" value="assignment" />
      <input type="hidden" name="active" value="true" />
      <div className="flex flex-col items-end gap-3 sm:flex-row">
        <label className="w-full min-w-0 flex-1 space-y-2 text-sm font-bold text-zinc-800">
          <span>{t('assignTitle')}</span>
          <select name="session_id" required disabled={pending} defaultValue="" className={inputClass}>
            <option value="" disabled>{t('chooseSession')}</option>
            {options.map(item => <option value={item.id} key={item.id}>{item.label}</option>)}
          </select>
        </label>
        <button type="submit" disabled={pending} className={primary}>
          {pending ? t('saving') : t('assign')}
        </button>
      </div>
    </form>
  );
}

interface AccessProps {
  locale: string;
  userId: string;
  sessionId?: string;
  active: boolean;
}

function ConfirmAccess({ locale, userId, sessionId, active, onBack }: AccessProps & { onBack: () => void }) {
  const t = useTranslations('AdminStaff');
  const [confirmed, setConfirmed] = useState(false);
  const [state, action, pending] = useActionState(changeAdminStaffAccess, initialState);
  const label = sessionId ? 'revoke' : active ? 'disable' : 'enable';
  const help = sessionId ? 'revokeHelp' : active ? 'disableHelp' : 'enableHelp';
  return (
    <form action={action} className="w-full space-y-3 rounded-xl border border-zinc-200 bg-zinc-50 p-4">
      <p className="font-bold text-zinc-900">{t(label)}</p>
      <p className="text-sm text-zinc-700">{t(help)}</p>
      <FormError state={state} />
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="user_id" value={userId} />
      <input type="hidden" name="kind" value={sessionId ? 'assignment' : 'staff'} />
      <input type="hidden" name="active" value={active ? 'false' : 'true'} />
      {sessionId && <input type="hidden" name="session_id" value={sessionId} />}
      <label className="flex items-start gap-2 text-sm font-semibold text-zinc-800">
        <input type="checkbox" name="confirmed" value="true" checked={confirmed}
          onChange={e => setConfirmed(e.target.checked)} disabled={pending}
          className="mt-0.5 h-4 w-4 accent-orange-600" />
        {t('understand')}
      </label>
      <div className="flex flex-wrap justify-end gap-2">
        <button type="button" onClick={onBack} disabled={pending} className={neutral}>{t('cancel')}</button>
        <button type="submit" disabled={!confirmed || pending}
          className={active ? 'rounded-xl bg-red-700 px-4 py-2 text-sm font-bold text-white disabled:opacity-50' : primary}>
          {pending ? t('saving') : t('confirm')}
        </button>
      </div>
    </form>
  );
}

export function StaffAccessControl(props: AccessProps) {
  const t = useTranslations('AdminStaff');
  const [open, setOpen] = useState(false);
  if (open) return <ConfirmAccess {...props} onBack={() => setOpen(false)} />;
  return (
    <button type="button" onClick={() => setOpen(true)} className={props.active ? danger : neutral}>
      {t(props.sessionId ? 'revoke' : props.active ? 'disable' : 'enable')}
    </button>
  );
}

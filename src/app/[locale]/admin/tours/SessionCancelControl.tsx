'use client';

import { useActionState, useState } from 'react';
import { useTranslations } from 'next-intl';
import {
  cancelAdminSession,
  type CancelSessionState,
} from '@/app/actions/admin-session-cancel';

interface Props {
  locale: string;
  sessionId: string;
  version: string;
}

const initialState: CancelSessionState = { status: 'idle' };

function Confirmation({
  locale, sessionId, version, onBack,
}: Props & { onBack: () => void }) {
  const t = useTranslations('AdminTours');
  const [confirmed, setConfirmed] = useState(false);
  const [state, action, pending] = useActionState(cancelAdminSession, initialState);
  const errors = {
    invalid: t('cancelSessionInvalid'),
    conflict: t('cancelSessionConflict'),
    busy: t('cancelSessionBusy'),
    protected: t('cancelSessionProtected'),
    error: t('cancelSessionError'),
  };

  return (
    <form action={action} className="w-full rounded-xl border border-red-200 bg-red-50 p-4">
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="session_id" value={sessionId} />
      <input type="hidden" name="version" value={version} />

      <p className="font-bold text-red-900">{t('confirmCancelSession')}</p>
      <p className="mt-2 text-sm text-red-800">{t('cancelSessionNotice')}</p>

      <label className="mt-4 flex items-start gap-3 text-sm font-semibold text-zinc-800">
        <input
          type="checkbox"
          name="confirmed"
          value="true"
          checked={confirmed}
          required
          disabled={pending}
          onChange={event => setConfirmed(event.target.checked)}
          className="mt-0.5 h-5 w-5 shrink-0 accent-red-700"
        />
        {t('cancelSessionUnderstand')}
      </label>

      {state.status !== 'idle' && (
        <p role="alert" className="mt-3 rounded-lg border border-red-200 bg-white p-3 text-sm text-red-800">
          {errors[state.status]}
        </p>
      )}

      <div className="mt-4 flex flex-wrap justify-end gap-2">
        <button
          type="button"
          onClick={onBack}
          disabled={pending}
          className="rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50 disabled:opacity-50"
        >
          {t('keepSession')}
        </button>
        <button
          type="submit"
          disabled={!confirmed || pending || state.status === 'conflict' || state.status === 'protected' || state.status === 'invalid'}
          className="rounded-xl bg-red-700 px-4 py-2.5 text-sm font-bold text-white hover:bg-red-800 disabled:opacity-50"
        >
          {pending ? t('cancelSessionSaving') : t('cancelSessionPermanently')}
        </button>
      </div>
    </form>
  );
}

export default function SessionCancelControl(props: Props) {
  const t = useTranslations('AdminTours');
  const [confirming, setConfirming] = useState(false);

  return confirming ? (
    <Confirmation {...props} onBack={() => setConfirming(false)} />
  ) : (
    <button
      type="button"
      onClick={() => setConfirming(true)}
      className="rounded-xl border border-red-200 px-4 py-2.5 text-sm font-bold text-red-700 hover:bg-red-50"
    >
      {t('cancelSession')}
    </button>
  );
}

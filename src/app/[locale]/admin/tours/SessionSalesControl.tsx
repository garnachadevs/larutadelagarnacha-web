'use client';

import { useActionState, useState } from 'react';
import { useTranslations } from 'next-intl';
import {
  configureAdminSessionSales,
  type SessionSalesState,
} from '@/app/actions/admin-session-sales';

interface Props {
  locale: string;
  sessionId: string;
  suspended: boolean;
}

const initialState: SessionSalesState = { status: 'idle' };

function ConfirmSalesChange({
  locale,
  sessionId,
  suspended,
  onCancel,
}: Props & { onCancel: () => void }) {
  const t = useTranslations('AdminTours');
  const [state, action, pending] = useActionState(
    configureAdminSessionSales,
    initialState,
  );
  const target = !suspended;
  const errorMessages = {
    invalid: t('salesInvalid'),
    busy: t('salesBusy'),
    error: t('salesError'),
  };
  const buttonClass = target
    ? 'bg-amber-700 hover:bg-amber-800 text-white'
    : 'bg-green-700 hover:bg-green-800 text-white';

  return (
    <form
      action={action}
      className="w-full rounded-xl border border-zinc-200 bg-zinc-50 p-4"
    >
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="session_id" value={sessionId} />
      <input type="hidden" name="suspended" value={String(target)} />
      <p className="text-sm font-bold text-zinc-900">
        {t(target ? 'confirmSuspendSales' : 'confirmResumeSales')}
      </p>
      <p className="mt-2 text-sm text-zinc-600">
        {t(target ? 'suspendSalesNotice' : 'resumeSalesNotice')}
      </p>
      {state.status !== 'idle' && (
        <p role="alert" className="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-800">
          {errorMessages[state.status]}
        </p>
      )}
      <div className="mt-4 flex flex-wrap justify-end gap-2">
        <button
          type="button"
          onClick={onCancel}
          disabled={pending}
          className="rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-100 disabled:opacity-50"
        >
          {t('cancelSalesChange')}
        </button>
        <button
          type="submit"
          disabled={pending}
          className={`rounded-xl px-4 py-2.5 text-sm font-bold disabled:opacity-50 ${buttonClass}`}
        >
          {pending
            ? t('salesSaving')
            : t(target ? 'suspendSales' : 'resumeSales')}
        </button>
      </div>
    </form>
  );
}

export default function SessionSalesControl(props: Props) {
  const t = useTranslations('AdminTours');
  const [confirming, setConfirming] = useState(false);

  if (confirming) {
    return <ConfirmSalesChange {...props} onCancel={() => setConfirming(false)} />;
  }

  return (
    <button
      type="button"
      onClick={() => setConfirming(true)}
      className={`rounded-xl border px-4 py-2.5 text-sm font-bold ${
        props.suspended
          ? 'border-green-200 text-green-700 hover:bg-green-50'
          : 'border-amber-200 text-amber-800 hover:bg-amber-50'
      }`}
    >
      {t(props.suspended ? 'resumeSales' : 'suspendSales')}
    </button>
  );
}

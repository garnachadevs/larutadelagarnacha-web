'use client';

import { useActionState } from 'react';
import Link from 'next/link';
import { useTranslations } from 'next-intl';

import {
  publishAdminSession,
  type PublishSessionState,
} from '@/app/actions/admin-sessions';

const initialState: PublishSessionState = {
  status: 'idle',
};

export default function PublishSessionForm({
  locale,
  sessionId,
}: {
  locale: string;
  sessionId: string;
}) {
  const t = useTranslations('AdminPublishSession');

  const [state, action, pending] = useActionState(
    publishAdminSession,
    initialState,
  );

  return (
    <form action={action} className="space-y-5">
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="session_id" value={sessionId} />

      {state.status !== 'idle' && (
        <div
          role="alert"
          className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800"
        >
          {t(state.status)}
        </div>
      )}

      <div className="flex flex-wrap justify-end gap-3">
        <Link
          href={`/${locale}/admin/tours`}
          className="rounded-xl border border-zinc-200 px-5 py-3 text-sm font-bold text-zinc-700 hover:bg-zinc-50"
        >
          {t('cancel')}
        </Link>

        <button
          type="submit"
          disabled={pending}
          className="rounded-xl bg-orange-600 px-5 py-3 text-sm font-bold text-white hover:bg-orange-700 disabled:opacity-50"
        >
          {pending ? t('publishing') : t('confirm')}
        </button>
      </div>
    </form>
  );
}

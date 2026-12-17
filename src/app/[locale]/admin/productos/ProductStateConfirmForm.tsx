'use client';

import { useActionState, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useTranslations } from 'next-intl';
import {
  publishAdminProduct,
  configureAdminVariantActive,
  type ProductStateFormState,
} from '@/app/actions/admin-product-publication';

const initialState: ProductStateFormState = { status: 'idle' };

interface CommonProps {
  locale: string;
  productId: string;
  version: string;
}
type Props = CommonProps & (
  { mode: 'publish' } |
  { mode: 'activate' | 'deactivate'; variantId: string }
);

export default function ProductStateConfirmForm(props: Props) {
  const { locale, productId, version, mode } = props;
  const t = useTranslations('AdminProductPublication');
  const router = useRouter();
  const [confirmed, setConfirmed] = useState(false);
  const [state, action, pending] = useActionState(
    mode === 'publish' ? publishAdminProduct : configureAdminVariantActive,
    initialState,
  );
  const reloadNeeded = state.status === 'conflict' || state.status === 'protected';
  const label = mode === 'publish' ? 'publish' : mode === 'activate' ? 'activate' : 'deactivate';
  const confirmLabel = mode === 'publish' ? 'confirmPublish' : mode === 'activate' ? 'confirmActivate' : 'confirmDeactivate';

  return (
    <form action={action} className="space-y-5 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-8">
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="product_id" value={productId} />
      <input type="hidden" name="version" value={version} />
      {props.mode !== 'publish' && (
        <>
          <input type="hidden" name="variant_id" value={props.variantId} />
          <input type="hidden" name="active" value={props.mode === 'activate' ? 'true' : 'false'} />
        </>
      )}
      {state.status !== 'idle' && (
        <div role="alert" className="space-y-2 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
          <p>{t(state.status)}</p>
          {reloadNeeded && (
            <button type="button" className="font-bold underline" onClick={() => router.refresh()}>{t('refresh')}</button>
          )}
        </div>
      )}

      <label className="flex items-start gap-3 rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm font-semibold text-amber-900">
        <input type="checkbox" name="confirm" value="true" required checked={confirmed}
          disabled={pending || reloadNeeded}
          onChange={event => setConfirmed(event.target.checked)}
          className="mt-0.5 h-5 w-5 shrink-0 accent-orange-600" />
        {t(confirmLabel)}
      </label>

      <div className="flex flex-wrap justify-end gap-3 border-t border-zinc-100 pt-5">
        <Link href={`/${locale}/admin/productos`}
          className="rounded-xl border border-zinc-200 px-5 py-3 text-sm font-bold text-zinc-700 hover:bg-zinc-50">
          {t('cancel')}
        </Link>
        <button type="submit" disabled={!confirmed || pending || reloadNeeded}
          className={`rounded-xl px-5 py-3 text-sm font-bold text-white disabled:opacity-50 ${mode === 'deactivate' ? 'bg-amber-700 hover:bg-amber-800' : 'bg-orange-600 hover:bg-orange-700'}`}>
          {pending ? t('saving') : t(label)}
        </button>
      </div>
    </form>
  );
}

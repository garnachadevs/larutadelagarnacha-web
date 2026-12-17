'use client';

import { useActionState } from 'react';
import { useRouter } from 'next/navigation';
import { useTranslations } from 'next-intl';
import Link from 'next/link';
import { changeArchive } from '@/app/actions/admin-product-archive';

export default function ArchiveForm({ locale, productId, version, restore }: {
  locale: string; productId: string; version: string; restore: boolean;
}) {
  const t = useTranslations('AdminProducts');
  const router = useRouter();
  const [message, action, pending] = useActionState(changeArchive, null);
  return (
    <form action={action} className="space-y-4 border-t border-zinc-200 pt-5">
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="id" value={productId} />
      <input type="hidden" name="version" value={version} />
      {message && (
        <div role="alert" className="rounded-xl bg-amber-50 p-4 text-sm text-amber-950">
          <p>{t(message)}</p>
          <button type="button" className="mt-2 font-bold underline" onClick={() => router.refresh()}>{t('archiveRefresh')}</button>
        </div>
      )}
      <div className="flex flex-wrap justify-end gap-3">
        <Link className="rounded-xl border border-zinc-300 px-4 py-3 text-sm font-bold text-zinc-800" href={'/' + locale + '/admin/productos'}>{t('archiveCancel')}</Link>
        <button type="submit" name="decision" value={restore ? 'restore' : 'archive'} disabled={pending}
          className="rounded-xl bg-orange-700 px-4 py-3 text-sm font-bold text-white hover:bg-orange-800 disabled:opacity-60">
          {t(pending ? 'archiveSaving' : restore ? 'restoreItem' : 'archiveItem')}
        </button>
      </div>
    </form>
  );
}

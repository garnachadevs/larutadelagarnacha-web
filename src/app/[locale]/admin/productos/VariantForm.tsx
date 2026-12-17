'use client';

import { useActionState, useState } from 'react';
import Link from 'next/link';
import { useTranslations } from 'next-intl';
import {
  createAdminVariant,
  editAdminVariant,
  type EditableVariant,
  type VariantFormState,
} from '@/app/actions/admin-product-variants';

const initialState: VariantFormState = { status: 'idle' };

export default function VariantForm({
  locale, productId, variant,
}: { locale: string; productId: string; variant?: EditableVariant }) {
  const t = useTranslations('AdminVariantForm');
  const [values, setValues] = useState(() => ({
    sku: variant?.sku ?? '',
    talla: variant?.talla ?? '',
    color: variant?.color ?? '',
    precio: variant ? (variant.precio_centavos / 100).toFixed(2) : '',
  }));
  const [state, action, pending] = useActionState(
    variant ? editAdminVariant : createAdminVariant,
    initialState,
  );
  const identityLocked = variant?.identidad_protegida ?? false;
  const priceLocked = variant?.precio_protegido ?? false;
  const canSave = !variant || (!identityLocked || !priceLocked);
  const inputClass = 'mt-2 w-full rounded-xl border border-zinc-200 bg-white px-4 py-3 text-sm text-zinc-900 outline-none focus:border-orange-500 focus:ring-2 focus:ring-orange-100 read-only:bg-zinc-100 read-only:text-zinc-600';
  const fields = [
    { name: 'sku', max: 80 },
    { name: 'talla', max: 60 },
    { name: 'color', max: 60 },
  ] as const;

  return (
    <form action={action} className="space-y-6 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-8">
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="product_id" value={productId} />
      {variant && (
        <>
          <input type="hidden" name="variant_id" value={variant.id} />
          <input type="hidden" name="version" value={variant.version} />
        </>
      )}

      {state.status !== 'idle' && (
        <p role="alert" className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
          {t(state.status)}
        </p>
      )}

      {variant && (
        <div>
          <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
            <p className="text-sm font-bold text-zinc-800">{t('inventory')}</p>
            <span className={`rounded-full px-3 py-1 text-xs font-bold ${variant.activo ? 'bg-green-50 text-green-700' : 'bg-zinc-100 text-zinc-600'}`}>
              {t(variant.activo ? 'active' : 'inactive')}
            </span>
          </div>
          <dl className="grid grid-cols-3 gap-3">
            {([
              ['stock', variant.existencias],
              ['reserved', variant.reservadas],
              ['available', variant.disponibles],
            ] as const).map(([label, count]) => (
              <div key={label} className="rounded-xl bg-zinc-50 p-3 sm:p-4">
                <dt className="text-xs text-zinc-600">{t(label)}</dt>
                <dd className="text-xl font-black text-zinc-900">{count ?? '—'}</dd>
              </div>
            ))}
          </dl>
        </div>
      )}

      <fieldset disabled={pending} className="grid gap-5 md:grid-cols-2">
        {fields.map(field => (
          <div key={field.name}>
            <label htmlFor={field.name} className="text-sm font-bold text-zinc-800">{t(field.name)}</label>
            <input id={field.name} name={field.name} required maxLength={field.max}
              readOnly={identityLocked} value={values[field.name]}
              onChange={e => setValues(current => ({ ...current, [field.name]: e.target.value }))}
              className={inputClass} />
            {!identityLocked && <p className="mt-2 text-xs text-zinc-500">{t(`${field.name}Help`)}</p>}
          </div>
        ))}

        <div>
          <label htmlFor="precio" className="text-sm font-bold text-zinc-800">{t('price')}</label>
          <input id="precio" name="precio" type="text" inputMode="decimal" maxLength={11}
            required readOnly={priceLocked} value={values.precio}
            onChange={e => setValues(current => ({ ...current, precio: e.target.value }))}
            className={inputClass} />
          <p className="mt-2 text-xs text-zinc-500">{t(priceLocked ? 'priceProtected' : 'priceHelp')}</p>
        </div>
      </fieldset>

      {identityLocked && (
        <p className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">{t('identityProtected')}</p>
      )}
      <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t(variant ? 'editNotice' : 'newNotice')}</p>

      <div className="flex flex-wrap justify-end gap-3 border-t border-zinc-100 pt-6">
        <Link href={`/${locale}/admin/productos`}
          className="rounded-xl border border-zinc-200 px-5 py-3 text-sm font-bold text-zinc-700 hover:bg-zinc-50">
          {t(canSave ? 'cancel' : 'back')}
        </Link>
        {canSave && (
          <button type="submit" disabled={pending}
            className="rounded-xl bg-orange-600 px-5 py-3 text-sm font-bold text-white hover:bg-orange-700 disabled:opacity-50">
            {pending ? t('saving') : t(variant ? 'saveChanges' : 'create')}
          </button>
        )}
      </div>
    </form>
  );
}

'use client';

import { useActionState, useState } from 'react';
import { useRouter } from 'next/navigation';
import { useTranslations } from 'next-intl';
import {
  registerAdminInventoryMovement,
  type InventoryFormState,
} from '@/app/actions/admin-inventory';

const initialState: InventoryFormState = { status: 'idle' };
type MovementType = 'entrada' | 'salida' | 'ajuste';

interface Props {
  locale: string;
  productId: string;
  variantId: string;
  version: string;
  requestId: string;
  stock: number;
  reserved: number;
}

export default function InventoryForm({
  locale, productId, variantId, version, requestId, stock, reserved,
}: Props) {
  const t = useTranslations('AdminInventory');
  const router = useRouter();
  const [type, setType] = useState<MovementType>('entrada');
  const [quantity, setQuantity] = useState('');
  const [reason, setReason] = useState('');
  const [confirmed, setConfirmed] = useState(false);

  const [state, action, pending] = useActionState(registerAdminInventoryMovement, initialState);

  const amount = Number(quantity);
  const amountValid = /^[0-9]{1,10}$/.test(quantity) && Number.isInteger(amount) &&
    amount <= 2147483647 && amount >= (type === 'ajuste' ? 0 : 1);
  const result = amountValid
    ? type === 'entrada' ? stock + amount : type === 'salida' ? stock - amount : amount
    : null;
  const outOfRange = result !== null && (result < 0 || result > 2147483647);
  const hitsReservation = result !== null && !outOfRange && result < reserved;
  const noChange = result !== null && result === stock;
  const valid = result !== null && !outOfRange && !hitsReservation && !noChange;
  const needsConfirmation = valid && result !== null && result < stock;
  const reloadNeeded = state.status === 'conflict' || state.status === 'duplicate';
  const canSubmit = valid && reason.trim().length >= 5 && reason.trim().length <= 500 &&
    (!needsConfirmation || confirmed) && !reloadNeeded && !pending;

  const inputClass = 'mt-2 w-full rounded-xl border border-zinc-200 bg-white px-4 py-3 text-sm text-zinc-900 outline-none focus:border-orange-500 focus:ring-2 focus:ring-orange-100';

  return (
    <form action={action} className="space-y-5 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-6">
      <h2 className="text-xl font-black text-zinc-900">{t('movementTitle')}</h2>
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="product_id" value={productId} />
      <input type="hidden" name="variant_id" value={variantId} />
      <input type="hidden" name="version" value={version} />
      <input type="hidden" name="request_id" value={requestId} />

      {state.status !== 'idle' && (
        <div role="alert" className="space-y-2 rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
          <p>{t(state.status)}</p>
          {reloadNeeded && (
            <button type="button" onClick={() => router.refresh()} className="font-bold underline">
              {t('refresh')}
            </button>
          )}
        </div>
      )}

      <fieldset disabled={pending || reloadNeeded} className="space-y-5">
        <div className="grid gap-5 md:grid-cols-2">
          <div>
            <label htmlFor="tipo" className="text-sm font-bold text-zinc-800">{t('type')}</label>
            <select id="tipo" name="tipo" value={type}
              onChange={e => {
                setType(e.target.value as MovementType);
                setQuantity('');
                setConfirmed(false);
              }} className={inputClass}>
              <option value="entrada">{t('entrada')}</option>
              <option value="salida">{t('salida')}</option>
              <option value="ajuste">{t('ajuste')}</option>
            </select>
          </div>
          <div>
            <label htmlFor="cantidad" className="text-sm font-bold text-zinc-800">
              {t(type === 'ajuste' ? 'physicalCount' : 'quantity')}
            </label>
            <input
              id="cantidad"
              name="cantidad"
              type="number"
              inputMode="numeric"
              min={type === 'ajuste' ? 0 : 1}
              max={2147483647}
              step={1}
              required
              value={quantity}
              onKeyDown={e => {
                if (['e', 'E', '+', '-', '.', ','].includes(e.key)) {
                  e.preventDefault();
                }
              }}
              onPaste={e => {
                if (!/^[0-9]{1,10}$/.test(
                  e.clipboardData.getData('text')
                )) {
                  e.preventDefault();
                }
              }}
              onDrop={e => e.preventDefault()}
              onChange={e => {
                const value = e.target.value;

                if (!/^[0-9]{0,10}$/.test(value)) return;

                setQuantity(value);
                setConfirmed(false);
              }}
              className={inputClass} />
            <p className="mt-2 text-xs text-zinc-500">{t(type === 'ajuste' ? 'adjustHelp' : 'quantityHelp')}</p>
          </div>
        </div>

        <div>
          <label htmlFor="motivo" className="text-sm font-bold text-zinc-800">{t('reason')}</label>
          <textarea id="motivo" name="motivo" required minLength={5} maxLength={500}
            rows={3} value={reason} onChange={e => setReason(e.target.value)} className={inputClass} />
          <p className="mt-2 text-xs text-zinc-500">{t('reasonHelp')}</p>
        </div>

        {quantity !== '' && !amountValid && (
          <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{t('invalidQuantity')}</p>
        )}
        {outOfRange && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{t('rangeError')}</p>}
        {hitsReservation && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{t('reservationError')}</p>}
        {noChange && <p className="rounded-xl bg-amber-50 p-3 text-sm text-amber-900">{t('noChange')}</p>}

        {valid && result !== null && (
          <div className="space-y-3 rounded-xl border border-zinc-200 bg-zinc-50 p-4" aria-live="polite">
            <p className="text-sm font-bold text-zinc-800">{t('preview')}</p>
            <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3">
              <div>
                <dt className="text-xs text-zinc-600">{t('stock')}</dt>
                <dd className="text-lg font-black text-zinc-900">{result}</dd>
              </div>
              <div>
                <dt className="text-xs text-zinc-600">{t('reserved')}</dt>
                <dd className="text-lg font-black text-zinc-900">{reserved}</dd>
              </div>
              <div>
                <dt className="text-xs text-zinc-600">{t('available')}</dt>
                <dd className="text-lg font-black text-zinc-900">{result - reserved}</dd>
              </div>
            </dl>
          </div>
        )}

        {needsConfirmation && (
          <label className="flex items-start gap-3 rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm font-semibold text-amber-900">
            <input type="checkbox" checked={confirmed} required
              onChange={e => setConfirmed(e.target.checked)}
              className="mt-0.5 h-5 w-5 shrink-0 accent-orange-600" />
            {t('confirmReduction')}
          </label>
        )}
      </fieldset>

      <div className="flex justify-end border-t border-zinc-100 pt-5">
        <button type="submit" disabled={!canSubmit}
          className="rounded-xl bg-orange-600 px-5 py-3 text-sm font-bold text-white hover:bg-orange-700 disabled:opacity-50">
          {pending ? t('saving') : t('save')}
        </button>
      </div>
    </form>
  );
}

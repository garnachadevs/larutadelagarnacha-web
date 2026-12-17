'use client';

import { useActionState, useState } from 'react';
import Link from 'next/link';
import { useTranslations } from 'next-intl';
import { toLocalMinute, type EditableSession } from '@/lib/admin-session-fields';

import {
  createAdminSession,
  editAdminSession,
  type SessionFormState,
} from '@/app/actions/admin-sessions';

const initialState: SessionFormState = {
  status: 'idle',
};

const initialValues = {
  inicio: '',
  fin: '',
  ventas_desde: '',
  ventas_hasta: '',
  precio: '',
  capacidad: '',
};

export default function SessionForm({
  locale,
  tourId,
  initialSession,
}: {
  locale: string;
  tourId: string;
  initialSession?: EditableSession;
}) {
  const t = useTranslations('AdminSessionForm');

  // Mantener la version inicial aunque haya una nueva renderizacion.
  const [originalSession] = useState(initialSession);
  const editing = originalSession !== undefined;
  const locked = originalSession?.tiene_compromisos === true;

  const [values, setValues] = useState(() => originalSession ? {
    inicio: toLocalMinute(originalSession.inicio_local),
    fin: toLocalMinute(originalSession.fin_local),
    ventas_desde: toLocalMinute(originalSession.ventas_desde_local),
    ventas_hasta: toLocalMinute(originalSession.ventas_hasta_local),
    precio: (originalSession.precio_centavos / 100).toFixed(2),
    capacidad: String(originalSession.capacidad),
  } : initialValues);
  const [pickup, setPickup] = useState(originalSession?.entrega_merch_habilitada ?? false);
  const metrics = useTranslations('AdminTours');

  const [state, action, pending] = useActionState(
    editing ? editAdminSession : createAdminSession,
    initialState,
  );

  const inputClass =
    'mt-2 w-full rounded-xl border border-zinc-200 bg-white px-4 py-3 text-sm text-zinc-900 outline-none focus:border-orange-500 focus:ring-2 focus:ring-orange-100 read-only:cursor-not-allowed read-only:bg-zinc-100 read-only:text-zinc-500';

  const dateFields = [
    'inicio',
    'fin',
    'ventas_desde',
    'ventas_hasta',
  ] as const;

  return (
    <form
      action={action}
      className="space-y-6 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-8"
    >
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="tour_id" value={tourId} />

      {originalSession && (
        <>
          <input type="hidden" name="session_id" value={originalSession.id} />
          <input type="hidden" name="version" value={originalSession.version} />
        </>
      )}
      {locked && (
        <input type="hidden" name="pickup" value={pickup ? 'true' : 'false'} />
      )}

      {state.status !== 'idle' && (
        <div
          role="alert"
          className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800"
        >
          {t(state.status)}
        </div>
      )}

      <p className="text-sm text-zinc-500">
        {t('timezone')}
      </p>

      {originalSession && (
        <div className="space-y-2">
          <p className="text-sm font-bold text-zinc-700">{t('currentInventory')}</p>
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
            {[
              { label: metrics('capacity'), value: originalSession.capacidad },
              { label: metrics('reserved'), value: originalSession.reservados },
              { label: metrics('sold'), value: originalSession.vendidos },
              { label: metrics('available'), value: originalSession.disponibles },
            ].map(metric => (
              <div key={metric.label} className="rounded-lg bg-zinc-50 p-3">
                <p className="text-xl font-black text-zinc-900">{metric.value}</p>
                <p className="text-xs text-zinc-500">{metric.label}</p>
              </div>
            ))}
          </div>
        </div>
      )}

      <fieldset disabled={pending} className="space-y-6">

        <div className="grid gap-5 md:grid-cols-2">
          {dateFields.map(field => (
            <div key={field}>
              <label
                htmlFor={field}
                className="text-sm font-bold text-zinc-800"
              >
                {t(field)}
              </label>

              <input
                id={field}
                name={field}
                type="datetime-local"
                step="60"
                required
                readOnly={locked}
                value={values[field]}
                onChange={event => setValues(current => ({
                  ...current,
                  [field]: event.target.value,
                }))}
                className={inputClass}
              />
            </div>
          ))}

          <div>
            <label
              htmlFor="precio"
              className="text-sm font-bold text-zinc-800"
            >
              {t('precio')}
            </label>

            <input
              id="precio"
              name="precio"
              type="number"
              min="0.01"
              max="21474836.47"
              step="0.01"
              required
              readOnly={locked}
              value={values.precio}
              onChange={event => setValues(current => ({
                ...current,
                precio: event.target.value,
              }))}
              className={inputClass}
            />
          </div>

          <div>
            <label
              htmlFor="capacidad"
              className="text-sm font-bold text-zinc-800"
            >
              {t('capacidad')}
            </label>

            <input
              id="capacidad"
              name="capacidad"
              type="number"
              min={locked ? (originalSession?.capacidad ?? 1) : 1}
              max="2147483647"
              step="1"
              required
              value={values.capacidad}
              onChange={event => setValues(current => ({
                ...current,
                capacidad: event.target.value,
              }))}
              className={inputClass}
            />
          </div>
        </div>

        <label className="flex items-start gap-3 rounded-xl border border-zinc-200 p-4 text-sm font-semibold text-zinc-800">
          <input
            type="checkbox"
            name="pickup"
            value="true"
            checked={pickup}
            disabled={locked}
            onChange={event => setPickup(event.target.checked)}
            className="mt-0.5 h-5 w-5 shrink-0 accent-orange-600"
          />
          {t('pickup')}
        </label>
      </fieldset>

      <div className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">
        {t(editing ? locked ? 'committedNotice' : 'editNotice' : 'draftNotice')}
      </div>

      <div className="flex flex-wrap justify-end gap-3 border-t border-zinc-100 pt-6">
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
          {pending ? t('saving') : t(editing ? 'saveChanges' : 'save')}
        </button>
      </div>
    </form>
  );
}

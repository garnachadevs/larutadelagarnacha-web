'use client';

import { useActionState, useState } from 'react';
import Link from 'next/link';
import { useTranslations } from 'next-intl';

import {
  createAdminTour,
  editAdminTour,
  type TourFormState,
} from '@/app/actions/admin-tours';

const initialState: TourFormState = {
  status: 'idle',
};

const initialValues = {
  nombre_es: '',
  nombre_en: '',
  slug: '',
  zona: '',
  paradas: '0',
  descripcion_es: '',
  descripcion_en: '',
};

type Field = keyof typeof initialValues;

export interface EditableTour {
  id: string;
  slug: string;
  nombre_es: string;
  nombre_en: string | null;
  descripcion_es: string | null;
  descripcion_en: string | null;
  zona: string;
  paradas: number;
  estado: 'borrador' | 'publicado';
  version: string;
}

function slugify(value: string): string {
  return value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 100)
    .replace(/-+$/, '');
}

export default function TourForm({
  locale,
  initialTour,
}: {
  locale: string;
  initialTour?: EditableTour;
}) {
  const t = useTranslations('AdminTourForm');

  // Conservar la version original aunque el servidor vuelva a renderizar la pagina.
  const [originalTour] = useState(initialTour);
  const editing = originalTour !== undefined;
  const locked = originalTour?.estado === 'publicado';

  const [values, setValues] = useState(() => originalTour ? {
    nombre_es: originalTour.nombre_es,
    nombre_en: originalTour.nombre_en ?? '',
    slug: originalTour.slug,
    zona: originalTour.zona,
    paradas: String(originalTour.paradas),
    descripcion_es: originalTour.descripcion_es ?? '',
    descripcion_en: originalTour.descripcion_en ?? '',
  } : initialValues);
  const [slugEdited, setSlugEdited] = useState(editing);

  const [state, action, pending] = useActionState(
    editing ? editAdminTour : createAdminTour,
    initialState,
  );

  function update(field: Field, value: string) {
    if (locked && (field === 'slug' || field === 'zona' || field === 'paradas')) {
      return;
    }

    if (field === 'slug') {
      setSlugEdited(true);
    }

    setValues(current => ({
      ...current,
      [field]: value,
      ...(field === 'nombre_es' && !slugEdited
        ? { slug: slugify(value) }
        : {}),
    }));
  }

  const inputClass =
    'mt-2 w-full rounded-xl border border-zinc-200 bg-white px-4 py-3 text-sm text-zinc-900 outline-none focus:border-orange-500 focus:ring-2 focus:ring-orange-100 read-only:cursor-not-allowed read-only:bg-zinc-100 read-only:text-zinc-500';

  const fields = [
    { name: 'nombre_es', required: true, maxLength: 160 },
    { name: 'nombre_en', required: false, maxLength: 160 },
    { name: 'slug', required: true, maxLength: 100 },
    { name: 'zona', required: true, maxLength: 120 },
  ] as const;

  return (
    <form
      action={action}
      className="space-y-6 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-8"
    >
      <input type="hidden" name="locale" value={locale} />

      {originalTour && (
        <>
          <input type="hidden" name="tour_id" value={originalTour.id} />
          <input type="hidden" name="version" value={originalTour.version} />
        </>
      )}

      {state.status !== 'idle' && (
        <div
          role="alert"
          className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800"
        >
          {t(state.status)}
        </div>
      )}

      <fieldset disabled={pending} className="space-y-6">

        <div className="grid gap-5 md:grid-cols-2">
          {fields.map(field => (
            <div key={field.name}>
              <label
                htmlFor={field.name}
                className="text-sm font-bold text-zinc-800"
              >
                {t(field.name)}
              </label>

              <input
                id={field.name}
                name={field.name}
                value={values[field.name]}
                onChange={event =>
                  update(field.name, event.target.value)
                }
                required={field.required}
                readOnly={locked && (field.name === 'slug' || field.name === 'zona')}
                maxLength={field.maxLength}
                pattern={field.name === 'slug'
                  ? '[a-z0-9]+(-[a-z0-9]+)*'
                  : undefined}
                className={inputClass}
              />

              {field.name === 'slug' && (
                <p className="mt-2 text-xs text-zinc-500">
                  {t(locked ? 'lockedSlugHelp' : editing ? 'editSlugHelp' : 'slugHelp')}
                </p>
              )}
            </div>
          ))}

          <div>
            <label
              htmlFor="paradas"
              className="text-sm font-bold text-zinc-800"
            >
              {t('paradas')}
            </label>

            <input
              id="paradas"
              name="paradas"
              type="number"
              min="0"
              max="2147483647"
              step="1"
              required
              readOnly={locked}
              value={values.paradas}
              onChange={event => update('paradas', event.target.value)}
              className={inputClass}
            />
          </div>
        </div>

        {(['descripcion_es', 'descripcion_en'] as const).map(field => (
          <div key={field}>
            <label
              htmlFor={field}
              className="text-sm font-bold text-zinc-800"
            >
              {t(field)}
            </label>

            <textarea
              id={field}
              name={field}
              rows={5}
              maxLength={5000}
              value={values[field]}
              onChange={event => update(field, event.target.value)}
              className={inputClass}
            />
          </div>
        ))}
      </fieldset>

      <div className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">
        {t(editing ? locked ? 'lockedNotice' : 'editDraftNotice' : 'draftNotice')}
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

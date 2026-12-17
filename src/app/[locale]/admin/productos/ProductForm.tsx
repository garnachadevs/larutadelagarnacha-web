'use client';

import { useActionState, useState } from 'react';
import Link from 'next/link';
import { useTranslations } from 'next-intl';
import {
  createAdminProduct,
  editAdminProduct,
  type EditableProduct,
  type ProductFormState,
} from '@/app/actions/admin-products';

const initialState: ProductFormState = { status: 'idle' };

function makeSlug(value: string) {
  return value.normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 100)
    .replace(/-+$/, '');
}

function initialValues(product?: EditableProduct) {
  return {
    nombre_es: product?.nombre_es ?? '',
    nombre_en: product?.nombre_en ?? '',
    slug: product?.slug ?? '',
    categoria: product?.categoria ?? 'merch',
    etiqueta_es: product?.etiqueta_es ?? '',
    etiqueta_en: product?.etiqueta_en ?? '',
    descripcion_es: product?.descripcion_es ?? '',
    descripcion_en: product?.descripcion_en ?? '',
  };
}

export default function ProductForm({
  locale, product,
}: { locale: string; product?: EditableProduct }) {
  const t = useTranslations('AdminProductForm');
  const [values, setValues] = useState(() => initialValues(product));
  const [slugEdited, setSlugEdited] = useState(Boolean(product));
  const [state, action, pending] = useActionState(
    product ? editAdminProduct : createAdminProduct,
    initialState,
  );
  const published = product?.estado === 'publicado';
  const inputClass = 'mt-2 w-full rounded-xl border border-zinc-200 bg-white px-4 py-3 text-sm text-zinc-900 outline-none focus:border-orange-500 focus:ring-2 focus:ring-orange-100 read-only:bg-zinc-100 read-only:text-zinc-600';
  const textareaClass = `${inputClass} min-h-32 resize-y`;

  const fields = [
    { name: 'etiqueta_es', max: 80 },
    { name: 'etiqueta_en', max: 80 },
  ] as const;
  const update = (field: keyof typeof values, value: string) =>
    setValues(current => ({ ...current, [field]: value }));

  return (
    <form action={action} className="space-y-6 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-8">
      <input type="hidden" name="locale" value={locale} />
      {product && (
        <>
          <input type="hidden" name="product_id" value={product.id} />
          <input type="hidden" name="version" value={product.version} />
        </>
      )}

      {state.status !== 'idle' && (
        <p role="alert" className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
          {t(state.status)}
        </p>
      )}

      <fieldset disabled={pending} className="space-y-6">
        <div className="grid gap-5 md:grid-cols-2">
          <div>
            <label htmlFor="nombre_es" className="text-sm font-bold text-zinc-800">{t('nombre_es')}</label>
            <input id="nombre_es" name="nombre_es" required maxLength={160}
              value={values.nombre_es}
              onChange={e => {
                const value = e.target.value;
                setValues(current => ({
                  ...current,
                  nombre_es: value,
                  ...(!product && !slugEdited ? { slug: makeSlug(value) } : {}),
                }));
              }}
              className={inputClass} />
          </div>

          <div>
            <label htmlFor="nombre_en" className="text-sm font-bold text-zinc-800">{t('nombre_en')}</label>
            <input id="nombre_en" name="nombre_en" maxLength={160} value={values.nombre_en}
              onChange={e => update('nombre_en', e.target.value)} className={inputClass} />
          </div>

          <div>
            <label htmlFor="slug" className="text-sm font-bold text-zinc-800">{t('slug')}</label>
            <input id="slug" name="slug" value={values.slug} required maxLength={100}
              pattern="[a-z0-9]+(-[a-z0-9]+)*" readOnly={published}
              onChange={e => {
                setSlugEdited(true);
                update('slug', e.target.value);
              }}
              aria-describedby="product-slug-help" className={inputClass} />
            <p id="product-slug-help" className="mt-2 text-xs text-zinc-500">
              {t(published ? 'slugProtected' : 'slugHelp')}
            </p>
          </div>

          <div>
            <label htmlFor="categoria" className="text-sm font-bold text-zinc-800">{t('categoria')}</label>
            <input id="categoria" name="categoria" value={values.categoria} required maxLength={80}
              pattern="[a-z0-9]+(-[a-z0-9]+)*" readOnly={published}
              onChange={e => update('categoria', e.target.value)}
              aria-describedby="product-category-help" className={inputClass} />
            <p id="product-category-help" className="mt-2 text-xs text-zinc-500">
              {t(published ? 'categoryProtected' : 'categoryHelp')}
            </p>
          </div>

          {fields.map(field => (
            <div key={field.name}>
              <label htmlFor={field.name} className="text-sm font-bold text-zinc-800">{t(field.name)}</label>
              <input id={field.name} name={field.name} maxLength={field.max}
                value={values[field.name]} onChange={e => update(field.name, e.target.value)}
                className={inputClass} />
            </div>
          ))}
        </div>

        {(['descripcion_es', 'descripcion_en'] as const).map(field => (
          <div key={field}>
            <label htmlFor={field} className="text-sm font-bold text-zinc-800">{t(field)}</label>
            <textarea id={field} name={field} rows={5} maxLength={5000} value={values[field]}
              onChange={e => update(field, e.target.value)} className={textareaClass} />
          </div>
        ))}
      </fieldset>

      <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">
        {t(product ? (published ? 'publishedNotice' : 'editNotice') : 'draftNotice')}
      </p>

      <div className="flex flex-wrap justify-end gap-3 border-t border-zinc-100 pt-6">
        <Link href={`/${locale}/admin/productos`}
          className="rounded-xl border border-zinc-200 px-5 py-3 text-sm font-bold text-zinc-700 hover:bg-zinc-50">
          {t('cancel')}
        </Link>
        <button type="submit" disabled={pending}
          className="rounded-xl bg-orange-600 px-5 py-3 text-sm font-bold text-white hover:bg-orange-700 disabled:opacity-50">
          {pending ? t('saving') : t(product ? 'saveChanges' : 'create')}
        </button>
      </div>
    </form>
  );
}

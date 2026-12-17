import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getTranslations } from 'next-intl/server';
import { Package, Images } from 'lucide-react';
import { requireAdminPanel } from '@/lib/admin-auth';
import AdminShell from '../AdminShell';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const PAGE_SIZE = 20;

interface Props {
  params: Promise<{ locale: string }>;
  searchParams: Promise<{ page?: string | string[] }>;
}

interface Variant {
  id: string;
  sku: string;
  talla: string;
  color: string;
  precio_centavos: number;
  activo: boolean;
  inventario_registrado: boolean;
  existencias: number | null;
  reservadas: number | null;
  disponibles: number | null;
}

interface ProductImage {
  id: string;
  ruta: string;
  alt_es: string | null;
  alt_en: string | null;
  orden: number;
}

interface Product {
  id: string;
  slug: string;
  nombre_es: string;
  nombre_en: string | null;
  descripcion_es: string | null;
  descripcion_en: string | null;
  categoria: string;
  etiqueta_es: string | null;
  etiqueta_en: string | null;
  estado: string;
  fecha_creacion: string;
  variantes: Variant[];
  imagenes: ProductImage[];
  total_productos: number | string;
}

function stateKey(state: string) {
  switch (state) {
    case 'borrador': return 'draft';
    case 'publicado': return 'published';
    case 'archivado': return 'archived';
    default: return 'unknown';
  }
}

function stateColor(state: string) {
  if (state === 'publicado') return 'bg-green-50 text-green-700';
  if (state === 'borrador') return 'bg-amber-50 text-amber-800';
  return 'bg-zinc-100 text-zinc-600';
}

export default async function AdminProductsPage({ params, searchParams }: Props) {
  const { locale: rawLocale } = await params;
  const locale = rawLocale === 'en' ? 'en' : 'es';
  const { supabase } = await requireAdminPanel(locale);
  const { page: pageParam } = await searchParams;
  const page = typeof pageParam === 'string' && /^[1-9]\d{0,6}$/.test(pageParam)
    ? Number(pageParam)
    : 1;

  const t = await getTranslations({ locale, namespace: 'AdminProducts' });

  const { data, error } = await supabase.rpc('listar_productos_admin', {
    p_limite: PAGE_SIZE,
    p_desplazamiento: (page - 1) * PAGE_SIZE,
  });

  if (error?.code === '42501') notFound();

  const products = Array.isArray(data) && !error ? data as Product[] : [];
  const total = products.length ? Number(products[0].total_productos) : 0;
  const failed = Boolean(error || !Array.isArray(data)
    || !Number.isSafeInteger(total) || total < 0
    || (products.length > 0 && total < (page - 1) * PAGE_SIZE + products.length));
  const pageCount = Math.max(1, Math.ceil(total / PAGE_SIZE));
  const base = `/${locale}/admin/productos`;
  const money = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX', {
    style: 'currency',
    currency: 'MXN',
    currencyDisplay: 'code',
  });
  const number = new Intl.NumberFormat(locale === 'en' ? 'en-US' : 'es-MX');
  const pageLink = (index: number) => index <= 1 ? base : `${base}?page=${index}`;
  const linkClass = 'rounded-xl border border-zinc-200 bg-white px-4 py-2.5 text-sm font-bold text-zinc-700 hover:bg-zinc-50';

  return (
    <AdminShell locale={locale} active="products">
      <div className="space-y-6">
        <header className="flex flex-wrap items-end justify-between gap-3">
          <div>
            <h1 className="text-3xl font-black text-zinc-900">{t('title')}</h1>
            <p className="mt-2 text-sm text-zinc-600">{t('subtitle')}</p>
          </div>
          {!failed && (
            <div className="flex flex-wrap items-center gap-3">
              {(products.length > 0 || page === 1) && (
                <p className="text-sm font-semibold text-zinc-600">
                  {t('total', { count: number.format(total) })}
                </p>
              )}
              <Link href={`${base}/nuevo`} className="rounded-xl bg-orange-600 px-4 py-3 text-sm font-bold text-white hover:bg-orange-700">
                + {t('newProduct')}
              </Link>
            </div>
          )}
        </header>

        {failed ? (
          <p role="alert" className="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-800">
            {t('loadError')}
          </p>
        ) : (
          <>
            {!products.length && (
              <div className="rounded-2xl border border-zinc-200 bg-white p-8 text-center shadow-sm">
                <Package className="mx-auto h-9 w-9 text-zinc-400" aria-hidden="true" />
                <p className="mt-3 text-sm text-zinc-700">{t(page === 1 ? 'empty' : 'emptyPage')}</p>
                {page > 1 && <Link href={base} className="mt-4 inline-block font-bold text-orange-700">{t('firstPage')}</Link>}
              </div>
            )}

            {products.map(product => {
              const name = locale === 'en' ? product.nombre_en || product.nombre_es : product.nombre_es;
              const description = locale === 'en'
                ? product.descripcion_en || product.descripcion_es
                : product.descripcion_es;
              const label = locale === 'en' ? product.etiqueta_en || product.etiqueta_es : product.etiqueta_es;
              const missing = product.variantes.some(v => !v.inventario_registrado);
              return (
                <article key={product.id} className="overflow-hidden rounded-2xl border border-zinc-200 bg-white shadow-sm">
                  <div className="space-y-3 p-5 sm:p-6">
                    <div className="flex flex-wrap items-start justify-between gap-3">
                      <div className="min-w-0 flex-1">
                        <h2 className="break-words text-xl font-black text-zinc-900">{name}</h2>
                        <p className="mt-1 break-words text-sm text-zinc-500">
                          {product.categoria} · {product.slug}
                        </p>
                        {label && <p className="mt-2 text-sm font-semibold text-orange-700">{label}</p>}
                      </div>
                      <div className="flex flex-wrap items-center gap-3">
                      <span className={`rounded-full px-3 py-1 text-xs font-bold ${stateColor(product.estado)}`}>
                        {t(stateKey(product.estado))}
                      </span>
                        {(product.estado === 'borrador' || product.estado === 'publicado') && (
                          <Link href={`${base}/${product.id}/editar`} className={linkClass}>
                            {t('editProduct')}
                          </Link>
                        )}
                        {product.estado === 'borrador' && (
                          <Link href={`${base}/${product.id}/publicar`} className="rounded-xl bg-orange-600 px-4 py-2.5 text-sm font-bold text-white hover:bg-orange-700">
                            {t('publishProduct')}
                          </Link>
                        )}
                      </div>
                    </div>
                    {description && <p className="whitespace-pre-wrap break-words text-sm text-zinc-600">{description}</p>}
                  </div>

                  <div className="space-y-4 border-t border-zinc-200 bg-zinc-50 p-5 sm:p-6">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                    <h3 className="flex items-center gap-2 font-bold text-zinc-900">
                      <Package className="h-5 w-5 text-orange-600" aria-hidden="true" />
                      {t('variants', { count: product.variantes.length })}
                    </h3>
                      {(product.estado === 'borrador' || product.estado === 'publicado') && (
                        <Link href={`${base}/${product.id}/variantes/nueva`} className="rounded-xl border border-orange-200 bg-white px-4 py-2.5 text-sm font-bold text-orange-700 hover:bg-orange-50">
                          + {t('newVariant')}
                        </Link>
                      )}
                    </div>
                    {missing && (
                      <p className="rounded-xl border border-amber-200 bg-amber-50 p-3 text-sm text-amber-900">
                        {t('missingInventoryNotice')}
                      </p>
                    )}
                    {product.variantes.length ? (
                      <div className="overflow-x-auto rounded-xl border border-zinc-200 bg-white">
                        <table className="w-full min-w-[700px] text-left text-sm">
                          <thead className="border-b border-zinc-200 bg-zinc-50 text-xs font-bold text-zinc-600">
                            <tr>
                              <th scope="col" className="px-4 py-3">{t('sku')}</th>
                              <th scope="col" className="px-4 py-3">{t('sizeColor')}</th>
                              <th scope="col" className="whitespace-nowrap px-4 py-3">{t('price')}</th>
                              <th scope="col" className="px-4 py-3">{t('state')}</th>
                              <th scope="col" className="px-4 py-3 text-right">{t('stock')}</th>
                              <th scope="col" className="px-4 py-3 text-right">{t('reserved')}</th>
                              <th scope="col" className="px-4 py-3 text-right">{t('available')}</th>
                            </tr>
                          </thead>
                          {product.variantes.map(variant => (
                            <tbody key={variant.id} className="border-b border-zinc-200 last:border-0">
                              <tr>
                                <th scope="row" className="min-w-[9rem] max-w-[15rem] break-words px-4 py-4 font-semibold text-zinc-900">{variant.sku}</th>
                                <td className="min-w-24 px-4 py-4 text-zinc-600">
                                  <p>{variant.talla === 'unica' ? t('oneSize') : variant.talla}</p>
                                  <p className="mt-1 text-xs">{variant.color === 'sin_color' ? t('noColor') : variant.color}</p>
                                </td>
                                <td className="whitespace-nowrap px-4 py-4 font-bold text-zinc-900">{money.format(variant.precio_centavos / 100)}</td>
                                <td className="px-4 py-4">
                                  <span className={`whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-semibold ${variant.activo ? 'bg-green-50 text-green-700' : 'bg-zinc-100 text-zinc-600'}`}>
                                    {t(variant.activo ? 'active' : 'inactive')}
                                  </span>
                                </td>
                                {variant.inventario_registrado ? (
                                  <>
                                    <td className="px-4 py-4 text-right tabular-nums text-zinc-700">{variant.existencias ?? '—'}</td>
                                    <td className="px-4 py-4 text-right tabular-nums text-zinc-700">{variant.reservadas ?? '—'}</td>
                                    <td className={`px-4 py-4 text-right font-bold tabular-nums ${variant.disponibles === 0 ? 'text-amber-700' : 'text-zinc-900'}`}>{variant.disponibles ?? '—'}</td>
                                  </>
                                ) : (
                                  <td colSpan={3} className="whitespace-nowrap px-4 py-4 text-center text-xs font-semibold text-amber-800">{t('missingInventory')}</td>
                                )}
                              </tr>
                              <tr>
                                <td colSpan={7} className="border-t border-zinc-100 bg-zinc-50/60 px-4 py-3">
                                  <div className="flex flex-wrap items-center justify-start gap-2">
                                    {(product.estado === 'borrador' || product.estado === 'publicado') && variant.inventario_registrado && (
                                      <Link href={`${base}/${product.id}/variantes/${variant.id}/editar`}
                                        aria-label={`${t('editVariant')}: ${variant.sku}`}
                                        className="whitespace-nowrap rounded-lg border border-zinc-200 bg-white px-3 py-2 text-xs font-bold text-zinc-700 hover:bg-zinc-50">
                                        {t('editVariant')}
                                      </Link>
                                    )}
                                    <Link href={`${base}/${product.id}/variantes/${variant.id}/inventario`}
                                      aria-label={`${t('manageInventory')}: ${variant.sku}`}
                                      className="whitespace-nowrap rounded-lg border border-orange-200 bg-white px-3 py-2 text-xs font-bold text-orange-700 hover:bg-orange-50">
                                      {t((product.estado === 'borrador' || product.estado === 'publicado') && variant.inventario_registrado ? 'manageInventory' : 'inventoryHistory')}
                                    </Link>
                                    {(product.estado === 'borrador' || product.estado === 'publicado') && variant.inventario_registrado && (
                                      <Link href={`${base}/${product.id}/variantes/${variant.id}/estado`}
                                        aria-label={`${t(variant.activo ? 'deactivateVariant' : 'activateVariant')}: ${variant.sku}`}
                                        className={`whitespace-nowrap rounded-lg border bg-white px-3 py-2 text-xs font-bold ${variant.activo ? 'border-amber-200 text-amber-800 hover:bg-amber-50' : 'border-green-200 text-green-700 hover:bg-green-50'}`}>
                                        {t(variant.activo ? 'deactivateVariant' : 'activateVariant')}
                                      </Link>
                                    )}
                                  </div>
                                </td>
                              </tr>
                            </tbody>
                          ))}
                        </table>
                      </div>
                    ) : <p className="text-sm text-zinc-500">{t('noVariants')}</p>}

                    <div className="flex flex-wrap justify-end gap-2">
                      <Link href={`${base}/${product.id}/archivo`} className="rounded-xl border border-zinc-300 bg-white px-4 py-2.5 text-sm font-bold text-zinc-800 hover:bg-zinc-50">
                        {t(product.estado === 'archivado' ? 'restoreItem' : 'archiveItem')}
                      </Link>
                      <Link href={`${base}/${product.id}/imagenes`} className="rounded-xl border border-orange-200 bg-white px-4 py-2.5 text-sm font-bold text-orange-700 hover:bg-orange-50">
                        {t(product.estado === 'archivado' ? 'viewImages' : 'manageImages')}
                      </Link>
                    </div>
                    {product.imagenes.length ? (
                      <details className="rounded-xl border border-zinc-200 bg-white p-4">
                        <summary className="cursor-pointer text-sm font-bold text-zinc-800">
                          {t('images', { count: product.imagenes.length })}
                        </summary>
                        <ol className="mt-3 space-y-2">
                          {product.imagenes.map(image => {
                            const alt = locale === 'en' ? image.alt_en || image.alt_es : image.alt_es;
                            return (
                              <li key={image.id} className="flex items-start gap-3 rounded-lg bg-zinc-50 p-3 text-sm">
                                <Images className="mt-0.5 h-4 w-4 shrink-0 text-orange-600" aria-hidden="true" />
                                <div className="min-w-0">
                                  {alt && <p className="break-words font-semibold text-zinc-800">{alt}</p>}
                                  <p className="break-all text-xs text-zinc-500">{image.ruta}</p>
                                </div>
                              </li>
                            );
                          })}
                        </ol>
                      </details>
                    ) : <p className="text-sm text-zinc-500">{t('noImages')}</p>}
                  </div>
                </article>
              );
            })}

            {products.length > 0 && (
              <nav aria-label={t('pagination')} className="flex flex-wrap items-center justify-between gap-3">
                <p className="text-sm text-zinc-600">{t('pageInfo', { page, pages: pageCount })}</p>
                <div className="flex flex-wrap gap-2">
                  {page > 1 && <Link href={pageLink(page - 1)} className={linkClass}>{t('previous')}</Link>}
                  {page < pageCount && <Link href={pageLink(page + 1)} className={linkClass}>{t('next')}</Link>}
                </div>
              </nav>
            )}
          </>
        )}
      </div>
    </AdminShell>
  );
}

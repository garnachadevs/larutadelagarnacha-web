'use client';

import { useActionState, useEffect, useRef, useState } from 'react';
import Image from 'next/image';
import { useRouter } from 'next/navigation';
import { useTranslations } from 'next-intl';
import { ArrowDown, ArrowUp, ImagePlus, Star } from 'lucide-react';
import {
  cleanInterruptedProductUpload, removeGalleryPhoto, uploadAdminProductImage, reorderAdminProductImages, type GalleryFormState,
} from '@/app/actions/admin-product-images';
import { PRODUCT_IMAGE_COUNT_LIMIT, PRODUCT_IMAGE_INPUT_LIMIT, PRODUCT_IMAGE_MIME_TYPES } from '@/lib/product-image-rules';

const initial: GalleryFormState = { status: 'idle' };
const fieldClass = 'w-full rounded-xl border border-zinc-200 bg-white px-4 py-3 text-sm text-zinc-900 placeholder:text-zinc-400 disabled:bg-zinc-100 disabled:text-zinc-600 focus:border-orange-500 focus:outline-none focus:ring-1 focus:ring-orange-500';
const actionClass = 'rounded-lg border border-zinc-200 px-3 py-2 text-xs font-bold text-zinc-700 hover:bg-zinc-50 disabled:opacity-40 disabled:cursor-not-allowed';
const primaryClass = 'rounded-xl bg-orange-600 px-5 py-3 text-sm font-bold text-white hover:bg-orange-700 disabled:opacity-50 disabled:cursor-not-allowed';

interface CommonProps {
  locale: string;
  productId: string;
  version: string;
}

export interface DisplayImage {
  id: string;
  src: string;
  alt: string;
  label: string;
}

function HiddenFields({ locale, productId, version }: CommonProps) {
  return (
    <>
      <input type="hidden" name="locale" value={locale} />
      <input type="hidden" name="product_id" value={productId} />
      <input type="hidden" name="version" value={version} />
    </>
  );
}

function Feedback({ state }: { state: GalleryFormState }) {
  const t = useTranslations('AdminProductGallery');
  const router = useRouter();
  if (state.status === 'idle') return null;
  return (
    <div role="alert" className="space-y-2 rounded-xl bg-amber-50 p-4 text-sm text-amber-900">
      <p>{t(state.status)}</p>
      {['unconfirmed', 'conflict', 'full', 'protected', 'busy', 'retryError', 'uploadUnconfirmed', 'uploadCleanupError'].includes(state.status) && (
        <button type="button" className="font-bold underline" onClick={() => router.refresh()}>{t('refresh')}</button>
      )}
    </div>
  );
}

export function UploadGalleryForm(props: CommonProps & { count: number }) {
  const t = useTranslations('AdminProductGallery');
  const [state, action, pending] = useActionState(uploadAdminProductImage, initial);
  const [preview, setPreview] = useState('');
  const [selectionError, setSelectionError] = useState(false);
  const [altEs, setAltEs] = useState('');
  const [altEn, setAltEn] = useState('');
  const previewRef = useRef('');
  useEffect(() => () => { if (previewRef.current) URL.revokeObjectURL(previewRef.current); }, []);
  const full = props.count >= PRODUCT_IMAGE_COUNT_LIMIT;

  if (full) return <p className="rounded-xl bg-amber-50 p-4 text-sm text-amber-900">{t('full')}</p>;
  return (
    <form action={action} onSubmit={() => {
      if (previewRef.current) URL.revokeObjectURL(previewRef.current);
      previewRef.current = '';
      setPreview('');
    }} className="space-y-5 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-8">
      <HiddenFields {...props} />
      <h2 className="flex items-center gap-2 text-lg font-black text-zinc-900">
        <ImagePlus className="h-5 w-5 text-orange-600" aria-hidden="true" />{t('uploadTitle')}
      </h2>
      <div className="grid gap-5 md:grid-cols-[minmax(0,1fr)_220px]">
        <div className="space-y-4">
          <div>
            <label htmlFor="gallery-image" className="mb-2 block text-sm font-bold text-zinc-800">{t('file')}</label>
            <input id="gallery-image" name="image" type="file" required disabled={pending}
              accept={PRODUCT_IMAGE_MIME_TYPES.join(',')} className={`${fieldClass} file:mr-3 file:rounded-lg file:border-0 file:bg-zinc-100 file:px-3 file:py-1.5 file:font-semibold file:text-zinc-800 hover:file:bg-zinc-200`}
              onChange={event => {
                if (previewRef.current) URL.revokeObjectURL(previewRef.current);
                previewRef.current = '';
                setPreview('');
                const file = event.currentTarget.files?.[0];
                const bad = Boolean(file && (file.size < 1 || file.size > PRODUCT_IMAGE_INPUT_LIMIT ||
                  !PRODUCT_IMAGE_MIME_TYPES.some(type => type === file.type)));
                setSelectionError(bad);
                if (bad) event.currentTarget.value = '';
                else if (file) {
                  previewRef.current = URL.createObjectURL(file);
                  setPreview(previewRef.current);
                }
              }}
            />
            <p className="mt-2 text-xs text-zinc-500">{t('limits')}</p>
          </div>
          <div>
            <label htmlFor="gallery-alt-es" className="mb-2 block text-sm font-bold text-zinc-800">{t('altEs')}</label>
            <input id="gallery-alt-es" name="alt_es" value={altEs} onChange={e => setAltEs(e.target.value)}
              maxLength={200} className={fieldClass} disabled={pending} />
          </div>
          <div>
            <label htmlFor="gallery-alt-en" className="mb-2 block text-sm font-bold text-zinc-800">{t('altEn')}</label>
            <input id="gallery-alt-en" name="alt_en" value={altEn} onChange={e => setAltEn(e.target.value)}
              maxLength={200} className={fieldClass} disabled={pending} />
          </div>
        </div>
        <div>
          <p className="mb-2 text-sm font-bold text-zinc-800">{t('preview')}</p>
          <div className="relative aspect-square overflow-hidden rounded-xl border border-zinc-200 bg-zinc-50">
            <Image src={preview || '/brand/product-placeholder.svg'} alt={t('preview')} fill unoptimized sizes="220px" className="object-contain" />
          </div>
        </div>
      </div>
      {selectionError && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800">{t('invalidFile')}</p>}
      <Feedback state={state} />
      <p className="text-xs text-zinc-500">{t('publicNotice')}</p>
      <div className="flex justify-end border-t border-zinc-100 pt-4">
        <button type="submit" className={primaryClass} disabled={pending || !preview || selectionError}>
          {t(pending ? 'uploading' : 'upload')}
        </button>
      </div>
    </form>
  );
}

export function GalleryOrderForm(props: CommonProps & { images: DisplayImage[]; editable: boolean }) {
  const t = useTranslations('AdminProductGallery');
  const dialog = useRef<HTMLDialogElement>(null);
  const [target, setTarget] = useState<number | null>(null);
  const [result, remove, removing] = useActionState(removeGalleryPhoto, initial);
  const [images, setImages] = useState(props.images);
  const [state, action, pending] = useActionState(reorderAdminProductImages, initial);
  const changed = images.some((image, index) => props.images[index]?.id !== image.id);
  const editable = props.editable && images.length <= PRODUCT_IMAGE_COUNT_LIMIT;

  function move(from: number, to: number) {
    setImages(current => {
      if (from < 0 || to < 0 || from >= current.length || to >= current.length || from === to) return current;
      const next = [...current];
      const [image] = next.splice(from, 1);
      next.splice(to, 0, image);
      return next;
    });
  }

  return (
    <>
    <form action={action} className="space-y-5 rounded-2xl border border-zinc-200 bg-white p-5 shadow-sm sm:p-8">
      <HiddenFields {...props} />
      <input type="hidden" name="order" value={JSON.stringify(images.map(image => image.id))} />
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="text-lg font-black text-zinc-900">{t('galleryTitle')}</h2>
        <span className="text-sm font-semibold text-zinc-500">{t('count', { count: images.length, max: PRODUCT_IMAGE_COUNT_LIMIT })}</span>
      </div>
      {images.length === 0 ? (
        <p className="rounded-xl bg-zinc-50 p-5 text-sm text-zinc-600">{t('empty')}</p>
      ) : (
        <ol className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
          {images.map((image, index) => (
            <li key={image.id} className="overflow-hidden rounded-xl border border-zinc-200">
              <div className="relative aspect-square bg-zinc-50">
                <Image src={image.src} alt={image.alt} fill unoptimized sizes="(min-width: 1280px) 300px, 50vw" className="object-contain" />
                {index === 0 && (
                  <span className="absolute left-3 top-3 rounded-full bg-orange-600 px-3 py-1 text-xs font-bold text-white">{t('cover')}</span>
                )}
              </div>
              <div className="space-y-3 p-3">
                <p className="truncate text-sm font-semibold text-zinc-700" title={image.label}>{image.label}</p>
                {editable && (
                  <div className="flex flex-wrap items-center gap-2">
                    <button type="button" className={actionClass} disabled={pending || index === 0} onClick={() => move(index, index - 1)} aria-label={t('up')}>
                      <ArrowUp className="h-4 w-4" aria-hidden="true" />
                    </button>
                    <button type="button" className={actionClass} disabled={pending || index === images.length - 1} onClick={() => move(index, index + 1)} aria-label={t('down')}>
                      <ArrowDown className="h-4 w-4" aria-hidden="true" />
                    </button>
                    <button type="button" className={actionClass + ' flex items-center gap-1'} disabled={pending || index === 0} onClick={() => move(index, 0)}>
                      <Star className="h-4 w-4" aria-hidden="true" />{t('makeCover')}
                    </button>
                    <button type="button" disabled={changed || pending || removing}
                      className="rounded-lg border border-red-200 px-3 py-2 text-xs font-bold text-red-700 hover:bg-red-50 disabled:opacity-50"
                      onClick={() => { setTarget(index); dialog.current?.showModal(); }}>
                      {t('removePhoto')}
                    </button>
                  </div>
                )}
              </div>
            </li>
          ))}
        </ol>
      )}
      <Feedback state={state} />
      {changed && <p className="text-sm text-zinc-700">{t('saveFirst')}</p>}
      {editable && images.length > 1 && (
        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-zinc-100 pt-4">
          <p className="text-sm text-zinc-500">{t('orderHint')}</p>
          <div className="flex gap-2">
            <button type="button" className={actionClass} disabled={pending || !changed} onClick={() => setImages(props.images)}>{t('undo')}</button>
            <button type="submit" className={primaryClass} disabled={pending || !changed}>{t(pending ? 'saving' : 'saveOrder')}</button>
          </div>
        </div>
      )}
    </form>
    <dialog ref={dialog} aria-labelledby="remove-photo-title"
      onCancel={event => { if (removing) event.preventDefault(); }}
      className="m-auto w-[92%] max-w-md rounded-2xl bg-white p-6 text-zinc-900 shadow-xl backdrop:bg-black/60">
      <form action={remove} className="space-y-4">
        <h2 id="remove-photo-title" className="text-lg font-black">{t('question')}</h2>
        {target !== null && images[target] && (
          <>
            <HiddenFields {...props} />
            <input type="hidden" name="mode" value="remove" />
            <input type="hidden" name="image_id" value={images[target].id} />
            <div className="relative h-40 rounded-xl bg-zinc-50">
              <Image src={images[target].src} alt={images[target].alt} fill unoptimized className="object-contain" />
            </div>
            <p className="text-sm">{t('permanent')} {images.length === 1 ? t('lastPhoto') : target === 0 ? t('nextCover') : null}</p>
          </>
        )}
        <Feedback state={result} />
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" className={actionClass} disabled={removing}
            onClick={() => dialog.current?.close()}>{t('keepPhoto')}</button>
          <button type="submit" name="confirm" value="yes" disabled={removing || target === null || pending || changed}
            className="rounded-lg bg-red-700 px-4 py-2 text-sm font-bold text-white disabled:opacity-60">
            {t(removing ? 'working' : 'removePhoto')}
          </button>
        </div>
      </form>
    </dialog>
    </>
  );
}

export function RetryPhoto(props: CommonProps & { imageId: string; count: number }) {
  const t = useTranslations('AdminProductGallery');
  const [state, action, pending] = useActionState(removeGalleryPhoto, initial);
  return (
    <form action={action} className="space-y-3 rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950">
      <HiddenFields {...props} />
      <input type="hidden" name="mode" value="retry" />
      <input type="hidden" name="image_id" value={props.imageId} />
      <p role="status">{t('queue', { count: props.count })}</p>
      <button type="submit" disabled={pending} className={actionClass + ' bg-white'}>{t(pending ? 'working' : 'retryFile')}</button>
      <Feedback state={state} />
    </form>
  );
}

export interface PendingUploadCleanup {
  id: string;
  hasFile: boolean;
  count: number;
}

export function UploadCleanupPanel(props: CommonProps & {
  item: PendingUploadCleanup | null;
  unavailable: boolean;
}) {
  const t = useTranslations('AdminProductGallery');
  const router = useRouter();
  const [confirm, setConfirm] = useState(false);
  const [state, action, pending] = useActionState(cleanInterruptedProductUpload, initial);

  return (
    <section className="space-y-3 rounded-2xl border border-zinc-200 bg-white p-5 text-zinc-900 shadow-sm sm:p-6">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-base font-black">{t('uploadCleanupTitle')}</h2>
        <button type="button" disabled={pending} className={actionClass}
          onClick={() => router.refresh()}>{t('refresh')}</button>
      </div>
      {props.unavailable ? (
        <p role="alert" className="rounded-lg bg-amber-50 p-3 text-sm text-amber-950">{t('uploadCleanupUnavailable')}</p>
      ) : props.item ? (
        <>
          <div role="status" className="space-y-1 rounded-xl bg-amber-50 p-4 text-sm text-amber-950">
            <p className="font-semibold">{t('uploadCleanupCount', { count: props.item.count })}</p>
            <p>{t(props.item.hasFile ? 'uploadCleanupFile' : 'uploadCleanupNoFile')}</p>
          </div>
          <form action={action} className="space-y-3">
            <HiddenFields {...props} />
            <input type="hidden" name="upload_id" value={props.item.id} />
            {confirm ? (
              <>
                <p className="text-sm text-zinc-700">{t('uploadCleanupConfirmNotice')}</p>
                <div className="flex flex-wrap gap-2">
                  <button type="button" disabled={pending} className={actionClass}
                    onClick={() => setConfirm(false)}>{t('uploadCleanupCancel')}</button>
                  <button type="submit" name="confirm" value="yes" disabled={pending}
                    className="rounded-lg bg-red-700 px-4 py-2 text-sm font-bold text-white hover:bg-red-800 disabled:opacity-60">
                    {t(pending ? 'working' : 'uploadCleanupConfirm')}
                  </button>
                </div>
              </>
            ) : (
              <button type="button" disabled={pending} className={actionClass}
                onClick={() => setConfirm(true)}>{t('uploadCleanupStart')}</button>
            )}
          </form>
          <Feedback state={state} />
        </>
      ) : (
        <p role="status" className="text-sm text-zinc-700">{t('uploadCleanupEmpty')}</p>
      )}
      <p className="text-xs text-zinc-600">{t('uploadCleanupWait')}</p>
    </section>
  );
}

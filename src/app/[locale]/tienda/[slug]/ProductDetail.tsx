
'use client';

import { useRef, useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useLocale } from 'next-intl';

import {
  ArrowLeft,
  ShoppingBag,
  ZoomIn,
  X,
  ChevronLeft,
  ChevronRight,
  ChevronDown,
} from 'lucide-react';

import {
  SIZES,
  type StoreProduct,
} from '@/data/store-products';

import { useCartStore } from '@/store/useCartStore';

interface Props {
  product: StoreProduct;
}

export default function ProductDetail({ product }: Props) {
  const locale = useLocale();
  const isEn = locale === 'en';

  // ==========================================
  // ESTADOS Y CONFIGURACIÓN
  // ==========================================

  const [size, setSize] = useState<string | null>(null);
  const [activeIndex, setActiveIndex] = useState(0);

  const dialogRef = useRef<HTMLDialogElement>(null);

  const addItem = useCartStore((state) => state.addItem);

  const images = Array.from(
    new Set([product.image, ...product.gallery])
  );

  const hasGallery = images.length > 1;

  const formattedPrice = new Intl.NumberFormat(
    locale === 'en' ? 'en-US' : 'es-MX',
    {
      style: 'currency',
      currency: 'MXN',
      currencyDisplay: 'narrowSymbol',
      maximumFractionDigits: 2,
      minimumFractionDigits: 0,
    }
  ).format(product.price);

  // ==========================================
  // CARRITO
  // ==========================================

  const handleAddToCart = () => {
    if (!size || !SIZES.includes(size)) return;

    addItem({
      id: product.id,
      type: 'product',
      title: product.title,
      price: product.price,
      image: product.image,
      selectedSize: size,
    });
  };

  // ==========================================
  // GALERÍA INTERACTIVA
  // ==========================================

  const openImage = (index: number) => {
    setActiveIndex(index);
    dialogRef.current?.showModal();
  };

  const closeImage = () => {
    dialogRef.current?.close();
  };

  const nextImage = () => {
    setActiveIndex(
      (prev) => (prev + 1) % images.length
    );
  };

  const prevImage = () => {
    setActiveIndex(
      (prev) =>
        (prev - 1 + images.length) % images.length
    );
  };

  // ==========================================
  // INTERFAZ
  // ==========================================

  return (
    <section className="min-h-screen bg-white pt-28 pb-20 text-zinc-900">

      <div className="max-w-[1600px] mx-auto px-4 sm:px-6 lg:px-10">

        {/* ==========================================
            1. NAVEGACIÓN
        ========================================== */}

        <div className="mb-6 lg:mb-8">

          <Link
            href={`/${locale}/tienda`}
            className="inline-flex items-center gap-2 text-sm font-semibold text-zinc-600 hover:text-orange-600 transition-colors"
          >
            <ArrowLeft className="w-4 h-4" />

            {isEn
              ? 'Back to store'
              : 'Volver a la tienda'}
          </Link>

        </div>

        {/* ==========================================
            2. DISTRIBUCIÓN PRINCIPAL
        ========================================== */}

        <div className="grid grid-cols-1 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)] gap-8 xl:gap-12 items-start">

          {/* ==========================================
              GALERÍA DE FOTOGRAFÍAS
          ========================================== */}

          <div className="min-w-0">

            <div
              className={`flex overflow-x-auto snap-x snap-mandatory gap-2 rounded-2xl lg:grid lg:overflow-visible ${
                hasGallery
                  ? 'lg:grid-cols-2'
                  : 'lg:grid-cols-1'
              }`}
            >

              {images.map((image, index) => (

                <button
                  key={`${image}-${index}`}
                  type="button"
                  onClick={() => openImage(index)}
                  aria-label={`${
                    isEn
                      ? 'Enlarge image'
                      : 'Ampliar imagen'
                  } ${index + 1}`}
                  className={`relative w-full shrink-0 snap-center overflow-hidden bg-zinc-100 rounded-xl group cursor-zoom-in ${
                    hasGallery
                      ? 'aspect-square'
                      : 'aspect-[4/3] lg:aspect-auto lg:h-[min(65vh,640px)]'
                  }`}
                >

                  <Image
                    src={image}
                    alt={`${product.title} - ${index + 1}`}
                    fill
                    sizes={
                      hasGallery
                        ? '(max-width: 1023px) 100vw, (max-width: 1600px) 30vw, 450px'
                        : '(max-width: 1023px) 100vw, (max-width: 1600px) 60vw, 900px'
                    }
                    className="object-contain p-4 lg:p-8 transition-transform duration-500 group-hover:scale-105"
                  />

                  {/* BOTÓN DE AMPLIACIÓN */}

                  <span className="absolute top-4 right-4 bg-white/90 backdrop-blur-sm p-3 rounded-full shadow-sm group-hover:bg-orange-500 group-hover:text-white transition-colors">

                    <ZoomIn className="w-5 h-5" />

                  </span>

                </button>

              ))}

            </div>

            {/* INDICADOR DE FOTOGRAFÍAS */}

            <div className="flex items-center justify-between mt-4 px-1">

              <p className="text-xs text-zinc-500">

                {isEn
                  ? 'Click an image to enlarge'
                  : 'Pulsa una imagen para ampliarla'}

              </p>

              <p className="text-xs font-medium text-zinc-500">

                {images.length}{' '}

                {isEn
                  ? images.length === 1
                    ? 'image'
                    : 'images'
                  : images.length === 1
                    ? 'imagen'
                    : 'imágenes'}

              </p>

            </div>

          </div>

          {/* ==========================================
              PANEL DE INFORMACIÓN Y COMPRA
          ========================================== */}

          <div className="min-w-0 lg:sticky lg:top-28">

            {/* CATEGORÍA */}

            <p className="text-xs font-bold uppercase tracking-[0.2em] text-orange-600 mb-3">

              Streetwear Garnachero

            </p>

            {/* NOMBRE DEL PRODUCTO */}

            <h1 className="text-3xl xl:text-4xl font-black uppercase tracking-tight leading-tight mb-3">

              {product.title}

            </h1>

            <p className="text-sm text-zinc-500 mb-6">

              {isEn
                ? 'Oversized T-shirt'
                : 'Playera de corte oversize'}

            </p>

            {/* PRECIO */}

            <div className="flex items-baseline gap-2 mb-6">

              <span className="text-3xl font-black">

                {formattedPrice}

              </span>

              <span className="text-sm font-medium text-zinc-600">

                MXN

              </span>

            </div>

            {/* ETIQUETA DEL PRODUCTO */}

            <div className="inline-flex px-3 py-1.5 bg-orange-50 text-orange-700 text-xs font-bold rounded-lg mb-6">

              {product.tag}

            </div>

            {/* ==========================================
                COLOR
            ========================================== */}

            <div className="border-t border-zinc-200 pt-6 mb-8">

              <p className="text-sm font-semibold mb-4">

                {isEn ? 'Color: Black' : 'Color: Negro'}

              </p>

              <div
                role="img"
                aria-label={isEn ? 'Black' : 'Negro'}
                className="w-10 h-10 rounded-full bg-zinc-950 ring-2 ring-orange-500 ring-offset-2"
              />

            </div>

            {/* ==========================================
                SELECTOR DE TALLAS
            ========================================== */}

            <div className="flex items-center justify-between gap-3 mb-3">

              <p className="text-sm font-bold">

                {isEn
                  ? 'Select your size'
                  : 'Selecciona tu talla'}

              </p>

              <a
                href="#size-guide"
                className="text-xs text-orange-600 underline underline-offset-4 hover:text-orange-700"
              >

                {isEn
                  ? 'Size guide'
                  : 'Guía de tallas'}

              </a>

            </div>

            <div className="grid grid-cols-4 gap-2 mb-6">

              {SIZES.map((item) => (

                <button
                  key={item}
                  type="button"
                  aria-pressed={size === item}
                  onClick={() => setSize(item)}
                  className={`py-4 border rounded-lg text-sm font-bold transition-all duration-200 ${
                    size === item
                      ? 'bg-zinc-950 text-white border-zinc-950 shadow-md'
                      : 'bg-white text-zinc-900 border-zinc-300 hover:border-zinc-950 hover:bg-zinc-50'
                  }`}
                >

                  {item}

                </button>

              ))}

            </div>

            {/* ==========================================
                AGREGAR AL CARRITO
            ========================================== */}

            <button
              type="button"
              onClick={handleAddToCart}
              disabled={!size}
              className="w-full py-4 px-5 bg-orange-500 hover:bg-orange-600 text-white rounded-xl font-bold flex items-center justify-center gap-3 shadow-lg shadow-orange-500/20 disabled:opacity-40 disabled:cursor-not-allowed disabled:shadow-none transition-all"
            >

              <ShoppingBag className="w-5 h-5" />

              {isEn
                ? 'Add to cart'
                : 'Agregar al carrito'}

            </button>

            {!size && (

              <p className="text-xs text-zinc-500 mt-3 text-center">

                {isEn
                  ? 'Please select a size first.'
                  : 'Selecciona una talla para continuar.'}

              </p>

            )}

            {/* AVISO TEMPORAL */}

            <p className="mt-5 text-xs text-zinc-500 leading-relaxed">

              {isEn
                ? 'Demo catalog. Availability is not yet verified.'
                : 'Catálogo de prueba. Disponibilidad por confirmar.'}

            </p>

            {/* ==========================================
                INFORMACIÓN DESPLEGABLE
            ========================================== */}

            <div className="mt-8 border-t border-zinc-200">

              {/* DESCRIPCIÓN */}

              <details
                open
                className="group border-b border-zinc-200 py-5"
              >

                <summary className="flex items-center justify-between font-bold text-sm cursor-pointer list-none [&::-webkit-details-marker]:hidden">

                  {isEn
                    ? 'Description'
                    : 'Descripción'}

                  <ChevronDown className="w-4 h-4 transition-transform group-open:rotate-180" />

                </summary>

                <p className="text-sm text-zinc-600 leading-relaxed mt-4">

                  {isEn
                    ? product.descriptionEn
                    : product.description}

                </p>

              </details>

              {/* GUÍA DE TALLAS */}

              <details
                id="size-guide"
                className="group border-b border-zinc-200 py-5 scroll-mt-28"
              >

                <summary className="flex items-center justify-between font-bold text-sm cursor-pointer list-none [&::-webkit-details-marker]:hidden">

                  {isEn
                    ? 'Size guide'
                    : 'Guía de tallas'}

                  <ChevronDown className="w-4 h-4 transition-transform group-open:rotate-180" />

                </summary>

                <div className="mt-4 bg-zinc-50 rounded-xl p-4">

                  <p className="text-sm text-zinc-600 leading-relaxed">

                    {isEn
                      ? 'Official product measurements coming soon.'
                      : 'Las medidas oficiales del producto estarán disponibles próximamente.'}

                  </p>

                </div>

              </details>

              {/* MATERIALES */}

              <details className="group border-b border-zinc-200 py-5">

                <summary className="flex items-center justify-between font-bold text-sm cursor-pointer list-none [&::-webkit-details-marker]:hidden">

                  {isEn
                    ? 'Materials and care'
                    : 'Materiales y cuidados'}

                  <ChevronDown className="w-4 h-4 transition-transform group-open:rotate-180" />

                </summary>

                <p className="mt-4 text-sm text-zinc-600 leading-relaxed">

                  {isEn
                    ? 'Material specifications and care instructions coming soon.'
                    : 'Las especificaciones de materiales y recomendaciones de lavado estarán disponibles próximamente.'}

                </p>

              </details>

              {/* ENVÍOS Y DEVOLUCIONES */}

              <details className="group border-b border-zinc-200 py-5">

                <summary className="flex items-center justify-between font-bold text-sm cursor-pointer list-none [&::-webkit-details-marker]:hidden">

                  {isEn
                    ? 'Shipping and returns'
                    : 'Envíos y devoluciones'}

                  <ChevronDown className="w-4 h-4 transition-transform group-open:rotate-180" />

                </summary>

                <p className="mt-4 text-sm text-zinc-600 leading-relaxed">

                  {isEn
                    ? 'Shipping and return conditions are pending.'
                    : 'Las condiciones de envío y devolución están por confirmar.'}

                </p>

              </details>

            </div>

          </div>

        </div>

      </div>

      {/* ==========================================
          3. VISOR INTERACTIVO DE FOTOGRAFÍAS
      ========================================== */}

      <dialog
        ref={dialogRef}
        aria-label={isEn ? 'Product gallery' : 'Galería del producto'}
        onKeyDown={(event) => {
          if (event.key === 'ArrowRight') nextImage();
          if (event.key === 'ArrowLeft') prevImage();
        }}
        className="fixed inset-0 m-auto w-[95vw] max-w-6xl h-[85dvh] max-h-[900px] p-0 border-0 bg-zinc-100 rounded-2xl overflow-hidden backdrop:bg-black/85"
      >

        <div className="relative w-full h-full">

          {/* CERRAR VISOR */}

          <button
            type="button"
            onClick={closeImage}
            aria-label={isEn ? 'Close' : 'Cerrar'}
            className="absolute top-4 right-4 z-20 p-3 bg-white rounded-full shadow-lg hover:bg-zinc-200 transition-colors"
          >

            <X className="w-6 h-6" />

          </button>

          {/* IMAGEN AMPLIADA */}

          <Image
            src={images[activeIndex] ?? product.image}
            alt={product.title}
            fill
            sizes="(max-width: 1200px) 95vw, 1152px"
            className="object-contain p-4 lg:p-10"
          />

          {/* NAVEGACIÓN ENTRE IMÁGENES */}

          {hasGallery && (

            <>

              <button
                type="button"
                onClick={prevImage}
                aria-label={isEn ? 'Previous image' : 'Imagen anterior'}
                className="absolute top-1/2 left-3 -translate-y-1/2 z-20 p-3 bg-white rounded-full shadow-lg hover:bg-orange-500 hover:text-white transition-colors"
              >

                <ChevronLeft className="w-6 h-6" />

              </button>

              <button
                type="button"
                onClick={nextImage}
                aria-label={isEn ? 'Next image' : 'Siguiente imagen'}
                className="absolute top-1/2 right-3 -translate-y-1/2 z-20 p-3 bg-white rounded-full shadow-lg hover:bg-orange-500 hover:text-white transition-colors"
              >

                <ChevronRight className="w-6 h-6" />

              </button>

            </>

          )}

          {/* CONTADOR */}

          <div className="absolute bottom-4 left-1/2 -translate-x-1/2 z-20 bg-zinc-950/80 text-white rounded-full px-4 py-2 text-xs font-medium">

            {activeIndex + 1} / {images.length}

          </div>

        </div>

      </dialog>

    </section>
  );
}

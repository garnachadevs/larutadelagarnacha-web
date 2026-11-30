'use client';

import { useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { motion } from 'framer-motion';
import { ShoppingBag, Star, ShieldCheck, ArrowRight } from 'lucide-react';
import { useLocale } from 'next-intl';

import type { CatalogProduct } from '@/types/catalog.types';
import {
  PRODUCT_PLACEHOLDER,
  colorLabel,
  variantLabel,
  priceLabel,
} from '@/lib/catalog-display';

import { useCartStore } from '@/store/useCartStore';

interface Props {
  products: CatalogProduct[];
}

export default function StoreCatalog({ products }: Props) {
  const locale = useLocale();
  const isEn = locale === 'en';

  const addItem = useCartStore((state) => state.addItem);

  // Cada opción corresponde a un UUID de variante.
  const [selectedVariants, setSelectedVariants] = useState<
    Record<string, string>
  >({});

  const handleVariantSelect = (productId: string, variantId: string) => {
    setSelectedVariants((prev) => ({
      ...prev,
      [productId]: variantId,
    }));
  };

  const handleBuyClick = (product: CatalogProduct) => {
    const variant = product.variants.find(
      (item) => item.id === selectedVariants[product.id]
    );

    if (!variant?.available) return;

    addItem({
      id: variant.id,
      type: 'product',
      title: `${product.title} · ${colorLabel(variant.color, isEn)}`,
      price: variant.priceCents / 100,
      image: product.image ?? PRODUCT_PLACEHOLDER,
      selectedSize: variant.size,
    });
  };

  return (
    <div className="min-h-screen bg-white font-sans selection:bg-orange-500/30 selection:text-orange-900 relative">

      {/* ==========================================
          1. HERO SECTION TIENDA
      ========================================== */}

      <section className="pt-32 pb-16 px-4 sm:px-6 lg:px-8 max-w-7xl mx-auto border-b border-zinc-200">

        <div className="flex flex-col md:flex-row md:items-end justify-between gap-8">

          <div className="max-w-3xl">

            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-orange-50 border border-orange-200 text-orange-600 text-xs font-bold tracking-wide uppercase mb-4 shadow-sm">

              <ShoppingBag className="w-3.5 h-3.5" />

              <span>
                {isEn ? 'Official Store' : 'Tienda Oficial'}
              </span>

            </div>

            <motion.h1
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              className="text-4xl md:text-6xl font-black text-zinc-900 tracking-tight leading-tight mb-4"
            >
              Streetwear{' '}
              <span className="text-orange-500">
                Garnachero
              </span>
            </motion.h1>

            <motion.p
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ delay: 0.1 }}
              className="text-lg text-zinc-600 leading-relaxed max-w-2xl"
            >
              {isEn
                ? 'Oversized fit, heavyweight cotton and prints inspired by your favorite tacos. Wear your neighborhood pride.'
                : 'Corte oversize, 100% algodón de alto gramaje y estampados resistentes a la grasa de tus tacos favoritos. Vístete de barrio.'}
            </motion.p>

          </div>

          <motion.div
            initial={{ opacity: 0, x: 20 }}
            animate={{ opacity: 1, x: 0 }}
            transition={{ delay: 0.2 }}
            className="flex items-center gap-3 bg-zinc-50 border border-zinc-200 p-4 rounded-2xl"
          >

            <ShieldCheck className="w-8 h-8 text-emerald-500" />

            <div>

              <p className="text-sm font-black text-zinc-900">
                {isEn ? 'Premium Quality' : 'Calidad Premium'}
              </p>

              <p className="text-xs text-zinc-500">
                {isEn
                  ? 'Shipping across Mexico'
                  : 'Envíos a todo México'}
              </p>

            </div>

          </motion.div>

        </div>

      </section>

      {/* ==========================================
          2. CATÁLOGO DE PRODUCTOS
      ========================================== */}

      <section className="py-20 bg-zinc-50 min-h-screen">

        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">

          <div className="mb-8 flex items-center justify-between">

            <h2 className="text-2xl font-black text-zinc-900">
              {isEn ? 'Our collection' : 'Nuestra colección'}
            </h2>

            <span className="text-sm text-zinc-500">
              {products.length}{' '}
              {isEn ? 'products' : 'productos'}
            </span>

          </div>

          <p className="mb-6 text-xs text-zinc-500">
            {isEn ? 'Demo stock. Adding to cart does not reserve items.' : 'Inventario de prueba. Agregar al carrito no reserva unidades.'}
          </p>

          {products.length === 0 && (
            <p className="rounded-2xl border border-zinc-200 bg-white p-8 text-center text-zinc-600">
              {isEn ? 'No published products yet.' : 'Todavía no hay productos publicados.'}
            </p>
          )}

          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-8">

            {products.map((product, idx) => {

              const selectedVariant = product.variants.find(
                (variant) => variant.id === selectedVariants[product.id] && variant.available
              );
              const colors = [...new Set(product.variants.map((variant) => variant.color))];
              const multipleColors = colors.length > 1;
              const colorText = selectedVariant
                ? colorLabel(selectedVariant.color, isEn)
                : colors.map((color) => colorLabel(color, isEn)).join(' / ');

              const productUrl =
                `/${locale}/tienda/${product.slug}`;

              return (

                <motion.article
                  key={product.id}
                  initial={{ opacity: 0, y: 20 }}
                  whileInView={{ opacity: 1, y: 0 }}
                  viewport={{ once: true }}
                  transition={{ delay: idx * 0.1 }}
                  className="bg-white border border-zinc-200 rounded-3xl overflow-hidden shadow-sm hover:shadow-xl hover:border-orange-300 transition-all duration-300 flex flex-col group"
                >

                  {/* IMAGEN DEL PRODUCTO */}

                  <Link
                    href={productUrl}
                    className="h-80 relative overflow-hidden bg-zinc-950 flex items-center justify-center p-6"
                  >

                    {/* ETIQUETA PROMOCIONAL */}

                    {product.tag && <div className="absolute top-4 left-4 z-10">

                      <span className="inline-flex items-center gap-1.5 px-3 py-1 bg-white/90 backdrop-blur-sm text-zinc-900 text-[10px] font-black uppercase tracking-wider rounded-lg shadow-sm">

                        <Star className="w-3 h-3 text-orange-500 fill-current" />

                        {product.tag}

                      </span>

                    </div>}

                    {/* FOTOGRAFÍA */}

                    <div className="relative w-full h-full">

                      <Image
                        src={product.image ?? PRODUCT_PLACEHOLDER}
                        alt={product.title}
                        fill
                        sizes="(max-width: 768px) 100vw, (max-width: 1024px) 50vw, 33vw"
                        className="object-contain group-hover:scale-105 transition-transform duration-500 drop-shadow-2xl"
                      />

                    </div>

                    {/* ACCESO AL DETALLE DEL PRODUCTO */}

                    <div className="absolute bottom-4 right-4 bg-white rounded-full p-3 shadow-md transition-transform group-hover:translate-x-1">

                      <ArrowRight className="w-5 h-5 text-zinc-900" />

                    </div>

                  </Link>

                  {/* INFORMACIÓN DEL PRODUCTO */}

                  <div className="p-6 flex flex-col flex-1">

                    <div className="flex justify-between items-start gap-3 mb-2">

                      <div>

                        <p className="text-[10px] font-bold text-zinc-400 uppercase tracking-widest mb-1">

                          {colorText ? `Color: ${colorText} • Oversize` : 'Oversize'}

                        </p>

                        <Link href={productUrl}>

                          <h3 className="text-lg font-black text-zinc-900 leading-tight hover:text-orange-500 transition-colors">

                            {product.title}

                          </h3>

                        </Link>

                      </div>

                      <p className="text-2xl font-black text-zinc-900 shrink-0">

                        {priceLabel(product, selectedVariant, locale)}

                        <span className="block text-xs text-zinc-500 font-bold">
                          MXN
                        </span>

                      </p>

                    </div>

                    {/* DESCRIPCIÓN */}

                    <p className="text-sm text-zinc-500 mb-6 flex-1">

                      {isEn
                        ? product.descriptionEn
                        : product.description}

                    </p>

                    {/* SELECTOR DE TALLAS */}

                    <div className="mb-6">

                      <div className="flex justify-between items-center gap-2 mb-2">

                        <span className="text-xs font-bold text-zinc-700">

                          {multipleColors
                            ? (isEn ? 'Size and color:' : 'Talla y color:')
                            : (isEn ? 'Select your size:' : 'Selecciona tu talla:')}

                        </span>

                        <Link
                          href={productUrl}
                          className="text-[10px] font-bold text-orange-600 underline underline-offset-2"
                        >
                          {isEn
                            ? 'Size information'
                            : 'Información de tallas'}
                        </Link>

                      </div>

                      <div className="flex flex-wrap gap-2">

                        {product.variants.map((variant) => (

                          <button
                            key={variant.id}
                            type="button"
                            aria-pressed={selectedVariant?.id === variant.id}
                            disabled={!variant.available}
                            onClick={() =>
                              handleVariantSelect(product.id, variant.id)
                            }
                            className={`flex-1 py-2 rounded-xl text-sm font-bold border transition-all ${
                              !variant.available
                                ? 'bg-zinc-100 text-zinc-400 border-zinc-200 cursor-not-allowed'
                                : selectedVariant?.id === variant.id
                                ? 'bg-zinc-900 text-white border-zinc-900 shadow-md'
                                : 'bg-white text-zinc-600 border-zinc-200 hover:border-zinc-400 hover:bg-zinc-50'
                            }`}
                          >
                            <span className={variant.available ? undefined : "line-through"}>
                              {variantLabel(variant, multipleColors, isEn)}
                            </span>
                            {!variant.available && (
                              <span className="block text-[10px] font-normal no-underline">
                                {isEn ? 'Sold out' : 'Agotado'}
                              </span>
                            )}
                          </button>

                        ))}

                      </div>

                    </div>

                    {/* AGREGAR AL CARRITO */}

                    <button
                      type="button"
                      disabled={!selectedVariant?.available}
                      onClick={() => handleBuyClick(product)}
                      className="w-full py-4 rounded-xl font-black text-sm transition-all flex items-center justify-center gap-2 bg-orange-500 hover:bg-orange-600 text-white shadow-lg shadow-orange-500/20 disabled:bg-zinc-200 disabled:text-zinc-500 disabled:shadow-none disabled:cursor-not-allowed"
                    >

                      <ShoppingBag className="w-5 h-5" />

                      {isEn
                        ? 'Add to cart'
                        : 'Agregar al carrito'}

                    </button>

                    {!selectedVariant?.available && (

                      <p className="text-center text-[11px] text-zinc-500 mt-2">

                        {!product.variants.some((variant) => variant.available)
                          ? (isEn ? 'No stock available' : 'Sin existencias disponibles')
                          : (isEn ? 'Select an option to continue' : 'Selecciona una opción para continuar')}

                      </p>

                    )}

                    {/* VER PRODUCTO COMPLETO */}

                    <Link
                      href={productUrl}
                      className="mt-3 w-full py-3 rounded-xl border border-zinc-200 hover:border-zinc-900 hover:bg-zinc-50 text-sm font-bold text-zinc-900 flex items-center justify-center gap-2 transition-all"
                    >

                      {isEn ? 'View product' : 'Ver producto'}

                      <ArrowRight className="w-4 h-4" />

                    </Link>

                  </div>

                </motion.article>

              );

            })}

          </div>

        </div>

      </section>

    </div>
  );
}

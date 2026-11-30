import { notFound } from 'next/navigation';
import { getCatalogProduct } from '@/lib/catalog';
import ProductDetail from './ProductDetail';

export const dynamic = 'force-dynamic';

interface Props {
  params: Promise<{
    locale: string;
    slug: string;
  }>;
}

export default async function ProductPage({ params }: Props) {
  const { locale, slug } = await params;
  const product = await getCatalogProduct(slug, locale);

  if (!product) {
    notFound();
  }

  return <ProductDetail key={`${locale}:${product.id}`} product={product} />;
}

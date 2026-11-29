
import { notFound } from 'next/navigation';
import { PRODUCTS } from '@/data/store-products';
import ProductDetail from './ProductDetail';

interface Props {
  params: Promise<{
    locale: string;
    slug: string;
  }>;
}

export default async function ProductPage({ params }: Props) {
  const { slug } = await params;

  const product = PRODUCTS.find(
    (item) => item.slug === slug
  );

  if (!product) {
    notFound();
  }

  return <ProductDetail product={product} />;
}

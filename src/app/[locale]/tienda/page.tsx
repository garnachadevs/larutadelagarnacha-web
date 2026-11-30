import { getCatalogProducts } from '@/lib/catalog';
import StoreCatalog from './StoreCatalog';

export const dynamic = 'force-dynamic';

interface Props {
  params: Promise<{ locale: string }>;
}

export default async function TiendaPage({ params }: Props) {
  const { locale } = await params;
  const products = await getCatalogProducts(locale);

  return <StoreCatalog key={locale} products={products} />;
}

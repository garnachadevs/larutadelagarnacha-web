export interface ProductVariant {
  id: string;
  sku: string;
  size: string;
  color: string;
  priceCents: number;
  available: boolean;
}

export interface CatalogProduct {
  id: string;
  slug: string;
  title: string;
  titleEs: string;
  titleEn: string;
  price: number | null;
  image: string | null;
  gallery: string[];
  tag: string;
  description: string;
  descriptionEn: string;
  category: string;
  variants: ProductVariant[];
}

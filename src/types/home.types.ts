
export type TourZone = 'Xochimilco' | 'Centro' | 'Tepito';

export type ProductCategory = 'Credencial' | 'Merch' | 'Salsas';

// ==========================================
// TOURS
// ==========================================

export interface Tour {
  id: string;
  title: string;
  zone: TourZone;
  price: number;
  duration: string;
  stops: number;
  spotsLeft: number;
  nextDate: string;
  image: string;
  includes: string[];
  description: string;
  bundleEligible: boolean;
}

// ==========================================
// PRODUCTOS
// ==========================================

export interface Product {
  id: string;
  name: string;
  category: ProductCategory;
  price: number;
  originalPrice?: number;
  badge?: string;
  description: string;
  image: string;
  isFeaturedBento?: boolean;
  benefits?: string[];
  sizes?: string[];
}

// ==========================================
// VIDEOS Y LUGARES GASTRONÓMICOS
// ==========================================

export interface VideoPlace {
  id: string;
  title: string;
  placeName: string;
  zone: TourZone;
  chiliRating: number;
  priceRange: string;
  youtubeUrl: string;

  mapCoordinates: {
    lat: number;
    lng: number;
  };

  thumbnail: string;
  views: string;
  relatedTourId?: string;
}

export interface CartItem {
  id: string;
  type: 'product' | 'tour';
  title: string;
  price: number;
  quantity: number;
  image: string;
  selectedSize?: string;
  // Los campos opcionales conservan la compatibilidad con carritos anteriores.
  titleEs?: string;
  titleEn?: string;
  color?: string;
  tourStartsAt?: string;
  tourDate?: string; // Fecha localizada de carritos anteriores.
}

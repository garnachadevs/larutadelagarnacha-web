export type TourSessionStatus = 'available' | 'sold-out' | 'not-open' | 'closed' | 'suspended';

export interface CatalogTourSession {
  id: string;
  startsAt: string;
  endsAt: string;
  priceCents: number;
  available: number;
  status: TourSessionStatus;
  merchDeliveryEnabled: boolean;
}

export interface CatalogTour {
  id: string;
  slug: string;
  title: string;
  titleEs: string;
  titleEn: string;
  description: string;
  zone: string;
  image: string;
  sessions: CatalogTourSession[];
  priceCents: number | null;
  durationMinutes: number | null;
}

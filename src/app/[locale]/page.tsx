import { HeroBanner } from '@/components/home/HeroBanner';
import { GallerySection } from '@/components/home/GallerySection';
import { ToursSection } from '@/components/home/ToursSection';
import { getTours } from '@/lib/tours';
import type { CatalogTour } from '@/types/tour.types';
import { FEATURED_TOUR_SLUGS } from '@/lib/tour-display';
import { AlburesSection } from '@/components/home/AlburesSection';
import { NotesSection } from '@/components/home/NotesSection';

export const dynamic = 'force-dynamic';

export default async function HomePage({ params }: { params: Promise<{ locale: string }> }) {
  const { locale } = await params;
  let tours: CatalogTour[] = [];
  let catalogUnavailable = false;
  try {
    tours = await getTours(locale);
  } catch {
    // A temporary catalog failure should not hide the rest of the home page.
    catalogUnavailable = true;
  }
  const featured = FEATURED_TOUR_SLUGS.flatMap(slug => tours.filter(tour => tour.slug === slug));

  return (
    <>
      <HeroBanner />
      <GallerySection />
      <ToursSection tours={featured} catalogUnavailable={catalogUnavailable} />
      <AlburesSection />
      <NotesSection />
    </>
  );
}

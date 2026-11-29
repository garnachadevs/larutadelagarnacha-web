import { HeroBanner } from '@/components/home/HeroBanner';
import { GallerySection } from '@/components/home/GallerySection';
import { ToursSection } from '@/components/home/ToursSection'; // <--- Importamos
import { AlburesSection } from '@/components/home/AlburesSection';
import { NotesSection } from '@/components/home/NotesSection';

export default async function HomePage({ params }: { params: Promise<{ locale: string }> }) {
  const { locale } = await params;

  return (
    <>
      <HeroBanner />
      <GallerySection />
      <ToursSection /> 
      <AlburesSection />
      <NotesSection />
    </>
  );
}
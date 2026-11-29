import { Header } from '@/components/layout/Header';
import { HeroBannerAlt } from '@/components/home/HeroBannerAlt';
import { Footer } from '@/components/layout/Footer';
import { CartDrawer } from '@/components/layout/CartDrawer';

export default function NuevaPagina() {
  return (
    <main className="min-h-screen bg-slate-950 font-sans selection:bg-orange-500/30 selection:text-orange-200">
      <Header />
      <HeroBannerAlt />
      <Footer />
      <CartDrawer />
    </main>
  );
}

import { HeroBannerAlt } from '@/components/home/HeroBannerAlt';
import { CartDrawer } from '@/components/layout/CartDrawer';

export default function NuevaPagina() {
  return (
    <div className="min-h-screen bg-slate-950 font-sans selection:bg-orange-500/30 selection:text-orange-200">
      <HeroBannerAlt />
      <CartDrawer />
    </div>
  );
}

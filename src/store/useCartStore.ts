import { create } from 'zustand';
import { persist, createJSONStorage } from 'zustand/middleware';
import type { CartItem } from '@/types/home.types';

interface CartStore {
  items: CartItem[];
  isOpen: boolean;
  // Conservados por compatibilidad: el tiempo real se muestra en checkout.
  reservationSecondsLeft: number | null;
  tickTimer: () => void;
  selectedZoneFilter: 'Todos' | 'Xochimilco' | 'Centro' | 'Tepito';
  openCart: () => void;
  closeCart: () => void;
  addItem: (item: Omit<CartItem, 'quantity'>, quantity?: number) => void;
  removeItem: (id: string, selectedSize?: string) => void;
  updateQuantity: (id: string, quantity: number, selectedSize?: string) => void;
  clearCart: () => void;
  setZoneFilter: (zone: CartStore['selectedZoneFilter']) => void;
  getCartMetrics: () => {
    totalItems: number; subtotal: number; hasTour: boolean; hasPhysicalProduct: boolean;
    isBundleActive: boolean; shippingCost: number; finalTotal: number;
  };
}
const maxFor = (item: Pick<CartItem, 'type'>) => item.type === 'tour' ? 7 : 10;
const same = (item: CartItem, id: string, size?: string) => item.id === id && item.selectedSize === size;

export const useCartStore = create<CartStore>()(persist((set, get) => ({
  items: [], isOpen: false, reservationSecondsLeft: null, tickTimer: () => {},
  selectedZoneFilter: 'Todos',
  openCart: () => set({ isOpen: true }),
  closeCart: () => set({ isOpen: false }),
  setZoneFilter: zone => set({ selectedZoneFilter: zone }),
  clearCart: () => set({ items: [] }),
  addItem: (item, quantity = 1) => set(state => {
    if (!Number.isInteger(quantity) || quantity < 1) return state;
    const found = state.items.find(i => same(i, item.id, item.selectedSize));
    const total = state.items.reduce((sum, i) => sum + i.quantity, 0);
    const increment = Math.min(quantity, maxFor(item) - (found?.quantity ?? 0), 20 - total);
    if (increment <= 0) return { isOpen: true };
    return {
      items: found ? state.items.map(i => i === found ? { ...item, quantity: i.quantity + increment } : i)
        : [...state.items, { ...item, quantity: increment }], isOpen: true,
    };
  }),
  removeItem: (id, size) => set(state => ({ items: state.items.filter(i => !same(i, id, size)) })),
  updateQuantity: (id, quantity, size) => set(state => {
    if (!Number.isInteger(quantity)) return state;
    const item = state.items.find(i => same(i, id, size));
    if (!item) return state;
    if (quantity <= 0) return { items: state.items.filter(i => i !== item) };
    const otherTotal = state.items.reduce((sum, i) => sum + (i === item ? 0 : i.quantity), 0);
    const next = Math.min(quantity, maxFor(item), 20 - otherTotal);
    return { items: state.items.map(i => i === item ? { ...i, quantity: next } : i) };
  }),
  getCartMetrics: () => {
    const { items } = get();
    const subtotal = items.reduce((sum, i) => sum + i.price * i.quantity, 0);
    return {
      totalItems: items.reduce((sum, i) => sum + i.quantity, 0), subtotal,
      hasTour: items.some(i => i.type === 'tour'), hasPhysicalProduct: items.some(i => i.type === 'product'),
      // Valores de compatibilidad, no constituyen una cotización de envío ni un total de pago.
      isBundleActive: false, shippingCost: 0, finalTotal: subtotal,
    };
  },
}), {
  name: 'lrg-cart-v2',
  storage: createJSONStorage(() => sessionStorage),
  partialize: state => ({ items: state.items }),
}));

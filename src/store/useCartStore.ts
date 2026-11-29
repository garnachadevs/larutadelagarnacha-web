import { create } from 'zustand';
import { CartItem } from '@/types/home.types';

interface CartStore {
  items: CartItem[];
  isOpen: boolean;
  reservationSecondsLeft: number | null; // 600 seg = 10 minutos
  selectedZoneFilter: 'Todos' | 'Xochimilco' | 'Centro' | 'Tepito';
  openCart: () => void;
  closeCart: () => void;
  addItem: (item: Omit<CartItem, 'quantity'>) => void;
  removeItem: (id: string, selectedSize?: string) => void;
  updateQuantity: (id: string, quantity: number, selectedSize?: string) => void;
  tickTimer: () => void;
  setZoneFilter: (zone: 'Todos' | 'Xochimilco' | 'Centro' | 'Tepito') => void;
  getCartMetrics: () => {
    totalItems: number;
    subtotal: number;
    hasTour: boolean;
    hasPhysicalProduct: boolean;
    isBundleActive: boolean;
    shippingCost: number;
    finalTotal: number;
  };
}

const STANDARD_SHIPPING = 149;

export const useCartStore = create<CartStore>((set, get) => ({
  items: [],
  isOpen: false,
  reservationSecondsLeft: null,
  selectedZoneFilter: 'Todos',

  openCart: () => set({ isOpen: true }),
  closeCart: () => set({ isOpen: false }),

  setZoneFilter: (zone) => set({ selectedZoneFilter: zone }),

  addItem: (newItem) =>
    set((state) => {
      const existingIndex = state.items.findIndex(
        (item) => item.id === newItem.id && item.selectedSize === newItem.selectedSize
      );

      let updatedItems: CartItem[];
      if (existingIndex > -1) {
        updatedItems = state.items.map((item, idx) =>
          idx === existingIndex ? { ...item, quantity: item.quantity + 1 } : item
        );
      } else {
        updatedItems = [...state.items, { ...newItem, quantity: 1 }];
      }

      const hasAnyTour = updatedItems.some((i) => i.type === 'tour');
      const nextTimer =
        hasAnyTour && state.reservationSecondsLeft === null
          ? 600 // Inicia el bloqueo de 10 minutos
          : state.reservationSecondsLeft;

      return {
        items: updatedItems,
        isOpen: true,
        reservationSecondsLeft: nextTimer,
      };
    }),

  removeItem: (id, selectedSize) =>
    set((state) => {
      const updatedItems = state.items.filter(
        (item) => !(item.id === id && item.selectedSize === selectedSize)
      );
      const stillHasTour = updatedItems.some((i) => i.type === 'tour');

      return {
        items: updatedItems,
        reservationSecondsLeft: stillHasTour ? state.reservationSecondsLeft : null,
      };
    }),

  updateQuantity: (id, quantity, selectedSize) =>
    set((state) => {
      if (quantity <= 0) {
        const filtered = state.items.filter(
          (item) => !(item.id === id && item.selectedSize === selectedSize)
        );
        const stillHasTour = filtered.some((i) => i.type === 'tour');
        return {
          items: filtered,
          reservationSecondsLeft: stillHasTour ? state.reservationSecondsLeft : null,
        };
      }

      return {
        items: state.items.map((item) =>
          item.id === id && item.selectedSize === selectedSize
            ? { ...item, quantity }
            : item
        ),
      };
    }),

  tickTimer: () =>
    set((state) => {
      if (state.reservationSecondsLeft === null) return state;
      if (state.reservationSecondsLeft <= 1) {
        // Si expira el tiempo, liberamos los tours del carrito
        const onlyProducts = state.items.filter((i) => i.type !== 'tour');
        return {
          items: onlyProducts,
          reservationSecondsLeft: null,
        };
      }
      return { reservationSecondsLeft: state.reservationSecondsLeft - 1 };
    }),

  getCartMetrics: () => {
    const { items } = get();
    const totalItems = items.reduce((acc, item) => acc + item.quantity, 0);
    const subtotal = items.reduce((acc, item) => acc + item.price * item.quantity, 0);
    const hasTour = items.some((item) => item.type === 'tour');
    const hasPhysicalProduct = items.some((item) => item.type === 'product');

    // Regla logística clave: Si lleva Tour + Producto físico, el envío es $0 (Entrega en mano en el Tour)
    const isBundleActive = hasTour && hasPhysicalProduct;
    const shippingCost = !hasPhysicalProduct
      ? 0
      : isBundleActive
      ? 0
      : STANDARD_SHIPPING;

    return {
      totalItems,
      subtotal,
      hasTour,
      hasPhysicalProduct,
      isBundleActive,
      shippingCost,
      finalTotal: subtotal + shippingCost,
    };
  },
}));
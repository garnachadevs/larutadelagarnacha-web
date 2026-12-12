import type { OrderDelivery } from '@/types/shipping.types';

export type OrderItemInput = { tipo: 'producto' | 'tour'; id: string; cantidad: number };
export type OrderItem = {
  id: string;
  tipo: 'producto' | 'tour';
  cantidad: number;
  precio_unitario_centavos: number;
  subtotal_centavos: number;
  nombre_es: string;
  nombre_en: string | null;
  talla: string | null;
  color: string | null;
  fecha_inicio_tour: string | null;
  sesion_tour_id: string | null;
};
export type ReservedOrder = {
  id: string;
  estado: 'reservado' | 'cancelado' | 'expirado' | 'confirmado_prueba';
  subtotal_centavos: number;
  fecha_expiracion: string;
  items: OrderItem[];
  delivery: OrderDelivery | null;
};
export type OrderActionResult = { ok: true } | { ok: false; code: string };

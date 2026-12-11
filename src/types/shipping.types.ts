export type ShippingRule = {
  tarifa_centavos: number;
  umbral_gratis_centavos: number;
  envio_gratis_habilitado: boolean;
};
export type ShippingAddress = {
  destinatario: string; telefono: string; codigo_postal: string;
  estado: string; municipio: string; colonia: string; calle: string;
  numero_exterior: string; numero_interior?: string; referencias?: string; pais: 'MX';
};
export type DeliveryInput = { metodo: 'domicilio'; direccion: ShippingAddress }
  | { metodo: 'sin_envio'; direccion: null }
  | { metodo: 'recogida_tour'; direccion: null; sesion_tour_id: string };
export type OrderDelivery = {
  metodo: 'domicilio' | 'sin_envio' | 'recogida_tour';
  sesion_recogida_id: string | null;
  direccion: ShippingAddress | null;
  subtotal_mercancia_centavos: number;
  subtotal_pedido_centavos: number;
  costo_envio_centavos: number;
  total_centavos: number;
};

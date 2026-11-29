// src/utils/mockData.ts
import { Perfil, Pedido } from '../types/database';

export const mockUsuarioGarnachero: Perfil = {
  id: "uuid-falso-1234-5678",
  wp_usuario_id: "845", // Simulando que venía de WordPress
  nombre: "Lalo",
  apellido: "Villar",
  telefono: "5512345678",
  avatar_url: "https://i.pravatar.cc/150?u=lalo", // Imagen de prueba
  rol: "cliente",
  fecha_creacion: new Date().toISOString(),
};

export const mockHistorialPedidos: Pedido[] = [
  {
    id: "LRG-8472-MXN",
    usuario_id: "uuid-falso-1234-5678",
    tipo_pedido: "tour",
    estado: "completado",
    total_pagado: 1550,
    fecha_compra: "2026-11-10T10:00:00Z",
  },
  {
    id: "LRG-9921-MXN",
    usuario_id: "uuid-falso-1234-5678",
    tipo_pedido: "store_merch",
    estado: "pendiente",
    total_pagado: 420, // Playera Sello Perdóname
    fecha_compra: "2026-11-14T15:30:00Z",
  }
];
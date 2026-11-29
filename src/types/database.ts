// src/types/database.ts

export interface Perfil {
  id: string; // El UUID de Supabase Auth
  wp_usuario_id: string | null; // El ID viejo de WordPress (puede estar vacío)
  nombre: string | null;
  apellido: string | null;
  telefono: string | null;
  avatar_url: string | null;
  rol: 'cliente' | 'admin';
  fecha_creacion: string;
}

// También adelantamos la interfaz de los pedidos para cuando hagas el historial
export interface Pedido {
  id: string; // Ej. LRG-8472-MXN
  usuario_id: string;
  tipo_pedido: 'tour' | 'store_merch';
  estado: 'completado' | 'pendiente' | 'cancelado';
  total_pagado: number;
  fecha_compra: string;
}
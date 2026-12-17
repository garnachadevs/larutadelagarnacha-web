// Tipos y conversion de los valores devueltos por obtener_sesion_admin.
export interface EditableSession {
  id: string;
  tour_id: string;
  slug_tour: string;
  nombre_es: string;
  nombre_en: string | null;
  inicio_local: string;
  fin_local: string;
  ventas_desde_local: string;
  ventas_hasta_local: string;
  precio_centavos: number;
  capacidad: number;
  reservados: number;
  vendidos: number;
  disponibles: number;
  entrega_merch_habilitada: boolean;
  estado: string;
  estado_tour: string;
  tiene_compromisos: boolean;
  editable: boolean;
  version: string;
}

// Los timestamps llegan ya convertidos por SQL a Ciudad de Mexico.
// No usar Date ni conversion a UTC al precargar datetime-local.
export function toLocalMinute(value: string): string {
  return value.replace(' ', 'T').slice(0, 16);
}

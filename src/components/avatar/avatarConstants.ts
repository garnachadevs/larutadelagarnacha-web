// src/components/avatar/avatarConstants.ts

export interface AvatarConfig {
  cuerpo: string;
  cabello: string;
  ropa: string;
  colorCuerpo: number;  // Grados de rotación de color (0-360)
  colorCabello: number;
  colorRopa: number;
}

export type CategoriaAvatar = 'cuerpo' | 'cabello' | 'ropa';

export const OPCIONES_AVATAR = {
  cuerpo: [{ id: "avatar1", nombre: "Base 1" }],
  cabello: [{ id: "cabello1", nombre: "Estilo 1" }, { id: "none", nombre: "Sin cabello" }],
  ropa: [{ id: "playera1", nombre: "Playera 1" }, { id: "none", nombre: "Sin ropa" }],
};

// Paleta de prueba usando grados para el hue-rotate
export const COLORES_PRUEBA = [
  { valor: 0, claseBg: "bg-neutral-200 dark:bg-neutral-700" }, // Original
  { valor: 45, claseBg: "bg-yellow-400" },
  { valor: 90, claseBg: "bg-green-500" },
  { valor: 180, claseBg: "bg-blue-500" },
  { valor: 270, claseBg: "bg-purple-500" },
  { valor: -45, claseBg: "bg-red-500" },
];
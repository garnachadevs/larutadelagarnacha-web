import { COLORES_PRUEBA, OPCIONES_AVATAR, type AvatarConfig } from '@/components/avatar/avatarConstants';

export interface ProfileFields {
  nombre: string | null;
  apellido: string | null;
  telefono: string | null;
}

export interface AccountProfile extends ProfileFields {
  id: string;
  email: string;
  fecha_creacion: string;
  avatar_config: AvatarConfig;
}

export const DEFAULT_AVATAR: AvatarConfig = {
  cuerpo: 'avatar1', cabello: 'cabello1', ropa: 'playera1',
  colorCuerpo: 0, colorCabello: 0, colorRopa: 0,
};

export function parseAvatar(value: unknown): AvatarConfig | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const v = value as Record<string, unknown>;
  const { cuerpo, cabello, ropa, colorCuerpo, colorCabello, colorRopa } = v;
  if (typeof cuerpo !== 'string' || typeof cabello !== 'string' || typeof ropa !== 'string' ||
      typeof colorCuerpo !== 'number' || typeof colorCabello !== 'number' || typeof colorRopa !== 'number') return null;
  if (!OPCIONES_AVATAR.cuerpo.some(o => o.id === cuerpo) ||
      !OPCIONES_AVATAR.cabello.some(o => o.id === cabello) ||
      !OPCIONES_AVATAR.ropa.some(o => o.id === ropa)) return null;
  if (![colorCuerpo, colorCabello, colorRopa].every(color => COLORES_PRUEBA.some(o => o.valor === color))) return null;
  return { cuerpo, cabello, ropa, colorCuerpo, colorCabello, colorRopa };
}

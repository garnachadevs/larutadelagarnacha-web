'use server';

import { createClient } from '@/utils/supabase/server';
import { parseAvatar, type ProfileFields } from '@/lib/profile-display';

type Result<T> = { ok: true; data: T } | { ok: false; reason: 'invalid' | 'unauthenticated' | 'failed' };

function optionalText(value: FormDataEntryValue | null, max: number): string | null | undefined {
  if (typeof value !== 'string' || value.length > max) return undefined;
  return value.trim() || null;
}

export async function saveProfile(formData: FormData): Promise<Result<ProfileFields>> {
  const nombre = optionalText(formData.get('nombre'), 100);
  const apellido = optionalText(formData.get('apellido'), 100);
  const telefono = optionalText(formData.get('telefono'), 32);
  if (nombre === undefined || apellido === undefined || telefono === undefined) {
    return { ok: false, reason: 'invalid' };
  }
  const supabase = await createClient();
  const { data: auth, error: authError } = await supabase.auth.getUser();
  if (authError || !auth.user) return { ok: false, reason: 'unauthenticated' };
  const fields = { nombre, apellido, telefono };
  const { data, error } = await supabase.from('perfiles').update(fields)
    .eq('id', auth.user.id).select('id').maybeSingle();
  if (error || !data) return { ok: false, reason: 'failed' };
  return { ok: true, data: fields };
}

export async function saveAvatar(value: unknown): Promise<Result<NonNullable<ReturnType<typeof parseAvatar>>>> {
  const config = parseAvatar(value);
  if (!config) return { ok: false, reason: 'invalid' };
  const supabase = await createClient();
  const { data: auth, error: authError } = await supabase.auth.getUser();
  if (authError || !auth.user) return { ok: false, reason: 'unauthenticated' };
  const { data, error } = await supabase.from('perfiles').update({ avatar_config: config })
    .eq('id', auth.user.id).select('id').maybeSingle();
  if (error || !data) return { ok: false, reason: 'failed' };
  return { ok: true, data: config };
}

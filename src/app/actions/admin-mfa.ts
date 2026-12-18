'use server';

import { readAdminMfa } from '@/lib/admin-mfa';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type ErrorCode = 'unavailable' | 'invalid' | 'existing' | 'verificationFailed';
type Failure = { ok: false; error: ErrorCode };
const fail = (error: ErrorCode): Failure => ({ ok: false, error });

export async function enrollAdminTotp(locale: string): Promise<Failure | { ok: true; id: string; uri: string }> {
  const state = await readAdminMfa(locale);
  if (!state) return fail('unavailable');
  if (state.aal !== 'aal1' || state.verified.length || state.pending.length || state.hasOtherFactor) return fail('existing');

  const { data, error } = await state.supabase.auth.mfa.enroll({
    factorType: 'totp',
    friendlyName: 'LRG Admin',
  });
  if (error || !data || data.type !== 'totp' || !UUID.test(data.id) ||
      !data.totp.uri.startsWith('otpauth://totp/')) return fail('unavailable');

  // Never log the response, persist the URI, or return session tokens.
  // The URI is used only to render the QR code in the current page.
  return { ok: true, id: data.id, uri: data.totp.uri };
}

export async function verifyAdminTotp(locale: string, factorId: unknown, code: unknown): Promise<Failure | { ok: true }> {
  const state = await readAdminMfa(locale);
  if (!state) return fail('unavailable');
  if (typeof factorId !== 'string' || !UUID.test(factorId) ||
      typeof code !== 'string' || !/^\d{6}$/.test(code)) return fail('invalid');
  const eligible = state.verified.length ? state.verified : state.pending;
  if (!eligible.some(factor => factor.id === factorId)) return fail('invalid');

  const { error } = await state.supabase.auth.mfa.challengeAndVerify({ factorId, code });
  if (error) return fail('verificationFailed');
  // Supabase SSR updates its session cookies; the next request checks AAL.
  return { ok: true };
}

export async function discardPendingAdminTotp(locale: string, factorId: unknown): Promise<Failure | { ok: true }> {
  const state = await readAdminMfa(locale);
  if (!state) return fail('unavailable');
  // No verified-factor removal or recovery bypass in the bootstrap UI.
  if (state.aal !== 'aal1' || state.verified.length || state.hasOtherFactor ||
      typeof factorId !== 'string' || !UUID.test(factorId) ||
      !state.pending.some(factor => factor.id === factorId)) return fail('invalid');
  const { error } = await state.supabase.auth.mfa.unenroll({ factorId });
  return error ? fail('unavailable') : { ok: true };
}

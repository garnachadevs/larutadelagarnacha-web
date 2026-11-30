'use server';

import { redirect } from 'next/navigation';
import { cookies } from 'next/headers';
import { createClient } from '@supabase/supabase-js';
import { readCaptchaToken } from '@/lib/auth-captcha';

const RECOVERY_COOKIE = 'lrg_recovery_email';
const COOKIE_DURATION = 1800;
const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const OTP_REGEX = /^\d{8}$/;
const cookieOptions = {
  httpOnly: true, secure: process.env.NODE_ENV === 'production',
  sameSite: 'lax' as const, maxAge: COOKIE_DURATION, path: '/',
};

function createRecoveryClient() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY || process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) throw new Error('Faltan las variables de Supabase.');
  return createClient(url, key, { auth: {
    persistSession: false, autoRefreshToken: false, detectSessionInUrl: false,
  } });
}

export async function requestPasswordReset(formData: FormData) {
  const locale = formData.get('locale') === 'en' ? 'en' : 'es';
  const email = formData.get('email');
  const captchaToken = readCaptchaToken(formData);
  if (!captchaToken) redirect(`/${locale}/recuperar-contrasena?error=captcha`);
  if (typeof email !== 'string' || email.length > 254 || !EMAIL_REGEX.test(email.trim())) {
    redirect(`/${locale}/recuperar-contrasena?error=validation`);
  }
  const normalizedEmail = email.trim().toLowerCase();
  const cookieStore = await cookies();
  cookieStore.delete(RECOVERY_COOKIE);
  const supabase = createRecoveryClient();
  const { error } = await supabase.auth.resetPasswordForEmail(normalizedEmail, { captchaToken });
  if (error) {
    console.error('[RECUPERACION]', { status: error.status, code: error.code });
    if (error.code === 'captcha_failed') redirect(`/${locale}/recuperar-contrasena?error=captcha`);
  }
  // Respuesta generica: no revelar si la cuenta existe.
  cookieStore.set(RECOVERY_COOKIE, normalizedEmail, cookieOptions);
  redirect(`/${locale}/recuperar-contrasena?step=confirm`);
}

export async function resendRecoveryCode(formData: FormData) {
  const locale = formData.get('locale') === 'en' ? 'en' : 'es';
  const cookieStore = await cookies();
  const email = cookieStore.get(RECOVERY_COOKIE)?.value;
  if (!email || email.length > 254 || !EMAIL_REGEX.test(email)) {
    redirect(`/${locale}/recuperar-contrasena?error=expired`);
  }
  const captchaToken = readCaptchaToken(formData);
  if (!captchaToken) redirect(`/${locale}/recuperar-contrasena?step=confirm&error=captcha`);
  const supabase = createRecoveryClient();
  const { error } = await supabase.auth.resetPasswordForEmail(email, { captchaToken });
  if (error) {
    console.error('[REENVIO RECUPERACION]', { status: error.status, code: error.code });
    if (error.code === 'captcha_failed') redirect(`/${locale}/recuperar-contrasena?step=confirm&error=captcha`);
  }
  cookieStore.set(RECOVERY_COOKIE, email, cookieOptions);
  redirect(`/${locale}/recuperar-contrasena?step=confirm&notice=resent`);
}

export async function resetPassword(formData: FormData) {
  const locale = formData.get('locale') === 'en' ? 'en' : 'es';
  const cookieStore = await cookies();
  const email = cookieStore.get(RECOVERY_COOKIE)?.value;
  const token = formData.get('token');
  const password = formData.get('password');
  const confirmation = formData.get('confirmation');
  if (!email || email.length > 254 || !EMAIL_REGEX.test(email)) {
    redirect(`/${locale}/recuperar-contrasena?error=expired`);
  }
  if (typeof token !== 'string' || !OTP_REGEX.test(token.trim())) {
    redirect(`/${locale}/recuperar-contrasena?step=confirm&error=code`);
  }
  if (typeof password !== 'string' || typeof confirmation !== 'string' ||
      password.length < 12 || new TextEncoder().encode(password).length > 72 || password !== confirmation) {
    redirect(`/${locale}/recuperar-contrasena?step=confirm&error=password`);
  }
  const supabase = createRecoveryClient();
  const { data, error: verificationError } = await supabase.auth.verifyOtp({ email, token: token.trim(), type: 'recovery' });
  if (verificationError || !data.session || !data.user) {
    console.error('[VERIFICACION RECUPERACION]', { status: verificationError?.status, code: verificationError?.code });
    redirect(`/${locale}/recuperar-contrasena?step=confirm&error=code`);
  }
  const { error: updateError } = await supabase.auth.updateUser({ password });
  if (updateError) {
    console.error('[CAMBIO CONTRASENA]', { status: updateError.status, code: updateError.code });
    await supabase.auth.signOut({ scope: 'local' });
    redirect(`/${locale}/recuperar-contrasena?step=confirm&error=update`);
  }
  const { error: logoutError } = await supabase.auth.signOut({ scope: 'global' });
  if (logoutError) console.error('[CIERRE SESIONES RECUPERACION]', { status: logoutError.status, code: logoutError.code });
  cookieStore.delete(RECOVERY_COOKIE);
  redirect(`/${locale}/login?notice=password-reset`);
}

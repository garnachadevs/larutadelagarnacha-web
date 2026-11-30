'use server';

import { redirect } from 'next/navigation';
import { cookies } from 'next/headers';
import { createClient } from '@/utils/supabase/server';
import { readCaptchaToken } from '@/lib/auth-captcha';

const REGISTRATION_COOKIE = 'lrg_pending_email';
const COOKIE_DURATION = 1800;
const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const OTP_REGEX = /^\d{8}$/;
const cookieOptions = {
  httpOnly: true, secure: process.env.NODE_ENV === 'production',
  sameSite: 'lax' as const, maxAge: COOKIE_DURATION, path: '/',
};

export async function register(formData: FormData) {
  const locale = formData.get('locale') === 'en' ? 'en' : 'es';
  const email = formData.get('email');
  const password = formData.get('password');
  const confirmation = formData.get('confirmation');
  const captchaToken = readCaptchaToken(formData);
  if (!captchaToken) redirect(`/${locale}/registro?error=captcha`);
  if (typeof email !== 'string' || typeof password !== 'string' ||
      typeof confirmation !== 'string' || !EMAIL_REGEX.test(email.trim()) ||
      email.length > 254 || password.length < 12 ||
      new TextEncoder().encode(password).length > 72 || password !== confirmation) {
    redirect(`/${locale}/registro?error=validation`);
  }
  const normalizedEmail = email.trim().toLowerCase();
  const cookieStore = await cookies();
  cookieStore.delete(REGISTRATION_COOKIE);
  const supabase = await createClient();
  const { data, error } = await supabase.auth.signUp({
    email: normalizedEmail, password, options: { captchaToken },
  });
  if (error) {
    console.error('[REGISTRO SUPABASE]', { status: error.status, code: error.code });
    redirect(`/${locale}/registro?error=${error.code === 'captcha_failed' ? 'captcha' : 'registration'}`);
  }
  if (data.session) {
    await supabase.auth.signOut({ scope: 'local' });
    redirect(`/${locale}/registro?error=configuration`);
  }
  cookieStore.set(REGISTRATION_COOKIE, normalizedEmail, cookieOptions);
  redirect(`/${locale}/registro?step=confirm`);
}

export async function confirmRegistration(formData: FormData) {
  const locale = formData.get('locale') === 'en' ? 'en' : 'es';
  const cookieStore = await cookies();
  const email = cookieStore.get(REGISTRATION_COOKIE)?.value;
  const token = formData.get('token');
  if (!email || email.length > 254 || !EMAIL_REGEX.test(email)) {
    redirect(`/${locale}/registro?error=expired`);
  }
  if (typeof token !== 'string' || !OTP_REGEX.test(token.trim())) {
    redirect(`/${locale}/registro?step=confirm&error=code`);
  }
  const supabase = await createClient();
  const { data, error } = await supabase.auth.verifyOtp({ email, token: token.trim(), type: 'email' });
  if (error || !data.session) {
    console.error('[VERIFICACION OTP]', { status: error?.status, code: error?.code });
    redirect(`/${locale}/registro?step=confirm&error=code`);
  }
  cookieStore.delete(REGISTRATION_COOKIE);
  redirect(`/${locale}/mi-cuenta`);
}

export async function resendRegistrationCode(formData: FormData) {
  const locale = formData.get('locale') === 'en' ? 'en' : 'es';
  const cookieStore = await cookies();
  const email = cookieStore.get(REGISTRATION_COOKIE)?.value;
  if (!email || email.length > 254 || !EMAIL_REGEX.test(email)) {
    redirect(`/${locale}/registro?error=expired`);
  }
  const captchaToken = readCaptchaToken(formData);
  if (!captchaToken) redirect(`/${locale}/registro?step=confirm&error=captcha`);
  const supabase = await createClient();
  const { error } = await supabase.auth.resend({ type: 'signup', email, options: { captchaToken } });
  if (error) {
    console.error('[REENVIO OTP]', { status: error.status, code: error.code });
    redirect(`/${locale}/registro?step=confirm&error=${error.code === 'captcha_failed' ? 'captcha' : 'resend'}`);
  }
  cookieStore.set(REGISTRATION_COOKIE, email, cookieOptions);
  redirect(`/${locale}/registro?step=confirm&notice=resent`);
}

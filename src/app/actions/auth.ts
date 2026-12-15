'use server';

import { redirect } from 'next/navigation';
import { createClient } from '@/utils/supabase/server';
import { readCaptchaToken, isLocalAuthTest } from '@/lib/auth-captcha';

export async function login(formData: FormData) {
  const locale = formData.get('locale') === 'en' ? 'en' : 'es';
  const email = formData.get('email');
  const password = formData.get('password');
  const captchaToken = readCaptchaToken(formData);

  if (!captchaToken && !isLocalAuthTest()) {
    redirect(`/${locale}/login?error=captcha`);
  }
  if (typeof email !== 'string' || typeof password !== 'string' ||
      !email.trim() || !password || email.length > 254 || password.length > 1024) {
    redirect(`/${locale}/login?error=1`);
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithPassword({
    email: email.trim(),
    password,
    options: captchaToken ? { captchaToken } : undefined,
  });
  if (error) {
    console.error('[LOGIN]', { status: error.status, code: error.code });
    redirect(`/${locale}/login?error=${error.code === 'captcha_failed' ? 'captcha' : '1'}`);
  }
  redirect(`/${locale}/mi-cuenta`);
}

export async function logout(formData: FormData) {
  const locale = formData.get('locale') === 'en' ? 'en' : 'es';
  const supabase = await createClient();
  const { error } = await supabase.auth.signOut({ scope: 'local' });
  if (error) throw new Error('No fue posible cerrar la sesion.');
  redirect(`/${locale}/login`);
}

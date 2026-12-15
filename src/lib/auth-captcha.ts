import 'server-only';

export function readCaptchaToken(formData: FormData): string | null {
  const value = formData.get('captchaToken');
  return typeof value === 'string' && value.length > 0 && value.length <= 2048 ? value : null;
}


// Exclusivamente para pruebas contra Supabase local.
// Nunca permite omitir CAPTCHA en produccion.

export function isLocalAuthTest(): boolean {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;

  return (
    process.env.NODE_ENV === 'development' &&
    process.env.LRG_LOCAL_AUTH_TEST === 'true' &&
    (
      url === 'http://127.0.0.1:54321' ||
      url === 'http://127.0.0.1:54321/'
    )
  );
}

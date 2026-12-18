import 'server-only';
import { isLocalTestEnvironment } from './local-test-environment.mjs';

export function readCaptchaToken(formData: FormData): string | null {
  const value = formData.get('captchaToken');
  return typeof value === 'string' && value.length > 0 && value.length <= 2048 ? value : null;
}


// Exclusivamente para pruebas contra Supabase local.
// Nunca permite omitir CAPTCHA en produccion.

export function isLocalAuthTest(): boolean {
  return isLocalTestEnvironment(process.env) &&
    process.env.LRG_LOCAL_AUTH_TEST === 'true';
}

import 'server-only';

export function readCaptchaToken(formData: FormData): string | null {
  const value = formData.get('captchaToken');
  return typeof value === 'string' && value.length > 0 && value.length <= 2048 ? value : null;
}

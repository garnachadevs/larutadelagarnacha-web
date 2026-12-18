import 'server-only';
import { requireAdminPanel } from '@/lib/admin-auth';

// Enrollment is a temporary local bootstrap. Existing admin authorization
// remains mandatory; AAL enforcement will be introduced after enrollment.
export async function readAdminMfa(locale: string) {
  const { supabase, user } = await requireAdminPanel(locale);
  const claims = await supabase.auth.getClaims();
  const jwt = claims.data?.claims;
  if (claims.error || !jwt || jwt.sub !== user.id) return null;
  const aal: 'aal1' | 'aal2' | null = jwt.aal === 'aal1'
    ? 'aal1'
    : jwt.aal === 'aal2'
      ? 'aal2'
      : null;

  if (aal === null) return null;

  const factors = await supabase.auth.mfa.listFactors();
  if (factors.error || !factors.data) return null;
  const all = factors.data.all;
  const totp = all.filter(factor => factor.factor_type === 'totp');
  const verified = totp.filter(factor => factor.status === 'verified');
  const pending = totp.filter(factor => factor.status === 'unverified');
  return { supabase, aal, verified, pending, hasOtherFactor: all.length !== totp.length };
}

import 'server-only';
import { requireAdminIdentity } from '@/lib/admin-auth';

// Membership is required for the challenge screen; approved MFA is
// required for every administrative operation.
export async function readAdminMfa(locale: string) {
  const { supabase, user } = await requireAdminIdentity(locale);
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
  const approval = await supabase.rpc('es_administrador_panel_mfa');
  if (approval.error) return null;
  const approvedSession = aal === 'aal2' && approval.data === true;
  return { supabase, aal, verified, pending, approvedSession, hasOtherFactor: all.length !== totp.length };
}

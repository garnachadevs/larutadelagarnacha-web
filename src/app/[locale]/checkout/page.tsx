import { isLocalTestEnvironment } from '@/lib/local-test-environment.mjs';
import { getCheckoutState } from '@/lib/orders';
import { getShippingRule } from '@/lib/shipping-config';
import { getPickupSessionIds } from '@/lib/pickup-sessions';
import CheckoutPanel from './CheckoutPanel';

export const dynamic = 'force-dynamic';

type CheckoutPageProps = {
  params: Promise<{
    locale: string;
  }>;
};

export default async function CheckoutPage({
  params,
}: CheckoutPageProps) {
  const { locale } = await params;

  const [state, rule, pickupSessionIds] = await Promise.all([getCheckoutState(), getShippingRule(), getPickupSessionIds()]);

  return (
    <CheckoutPanel
      key={state.userId ?? 'guest'}
      locale={locale}
      authenticated={!!state.userId}
      rule={rule}
      pickupSessionIds={pickupSessionIds}
      order={state.order}
      loadError={state.loadError}
      serverNow={state.serverNow}
      enabled={isLocalTestEnvironment(process.env)}
    />
  );
}
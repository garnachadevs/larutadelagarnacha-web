import { getCheckoutState } from '@/lib/orders';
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

  const state = await getCheckoutState();

  return (
    <CheckoutPanel
      key={state.userId ?? 'guest'}
      locale={locale}
      authenticated={!!state.userId}
      order={state.order}
      loadError={state.loadError}
      serverNow={state.serverNow}
      enabled={process.env.NODE_ENV === 'development'}
    />
  );
}
import PaymentVerification from './PaymentVerification';
export const dynamic = 'force-dynamic';

export default async function CheckoutSuccessPage({ params, searchParams }: { params: Promise<{ locale: string }>; searchParams: Promise<{ order?: string | string[] }> }) {
  const { locale } = await params;
  const { order } = await searchParams;
  return <PaymentVerification key={typeof order === 'string' ? order : ''} locale={locale === 'en' ? 'en' : 'es'} orderId={typeof order === 'string' ? order : ''} />;
}

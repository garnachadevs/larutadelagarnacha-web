'use server';
import { createDemoPreference, demoError } from '@/lib/mercadopago-demo';

export async function startDemoPayment(orderId: unknown): Promise<{ ok: true; url: string } | { ok: false; code: string }> {
  try { return { ok: true, url: await createDemoPreference(orderId) }; }
  catch (error) { return { ok: false, code: demoError(error) }; }
}

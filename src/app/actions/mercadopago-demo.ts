'use server';
import { createDemoPreference, demoError, inspectDemoPayment } from '@/lib/mercadopago-demo';

export async function startDemoPayment(orderId: unknown): Promise<{ ok: true; url: string } | { ok: false; code: string }> {
  try { return { ok: true, url: await createDemoPreference(orderId) }; }
  catch (error) { return { ok: false, code: demoError(error) }; }
}

export async function verifyDemoPayment(orderId: unknown) {
  try { return { ok: true as const, result: await inspectDemoPayment(orderId) }; }
  catch (error) { return { ok: false as const, code: demoError(error) }; }
}

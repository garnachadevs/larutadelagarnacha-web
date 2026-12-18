// Shared by server-only test operations and the local reconciliation CLI.
// Exact match: do not normalize URLs, allow aliases, or accept remote hosts.
export function isLocalTestEnvironment(env) {
  const url = env.NEXT_PUBLIC_SUPABASE_URL;
  return env.NODE_ENV === 'development' &&
    (url === 'http://127.0.0.1:54321' || url === 'http://127.0.0.1:54321/');
}

// Payment testing remains an independent, explicit opt-in.
export function isLocalTestPayments(env) {
  return isLocalTestEnvironment(env) && env.MERCADOPAGO_TEST_MODE === 'true';
}

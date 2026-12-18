type TestEnvironment = Readonly<Record<string, string | undefined>>;
export function isLocalTestEnvironment(env: TestEnvironment): boolean;
export function isLocalTestPayments(env: TestEnvironment): boolean;

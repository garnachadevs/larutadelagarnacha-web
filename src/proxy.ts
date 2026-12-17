
import { createServerClient } from '@supabase/ssr';
import createMiddleware from 'next-intl/middleware';
import { NextResponse, type NextRequest } from 'next/server';

const handleI18nRouting = createMiddleware({
  locales: ['es', 'en'],
  defaultLocale: 'es',
});

export default async function proxy(request: NextRequest) {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;

  const key =
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY ||
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

  if (!url || !key) {
    throw new Error('Faltan las variables de Supabase.');
  }

  const pathname = request.nextUrl.pathname;

  const locale = pathname.startsWith('/en/') ||
    pathname === '/en'
    ? 'en'
    : 'es';

  const isPrivateRoute =
    /^\/(es|en)\/(mi-cuenta|mis-pedidos|mis-boletos|control-acceso|admin)(\/|$)/.test(pathname);

  const isAuthRoute =
    /^\/(es|en)\/(login|registro|recuperar-contrasena|restablecer-contrasena)(\/|$)/.test(pathname);

  // Evitar consultas de autenticacion innecesarias
  // para visitantes que no tienen una sesion.

  const hasAuthCookie = request.cookies.getAll().some(
    ({ name }) =>
      /^sb-.+-auth-token(?:\.\d+)?$/.test(name)
  );

  const authResponse = NextResponse.next();

  let authenticated = false;

  if (hasAuthCookie) {
    const supabase = createServerClient(url, key, {
      cookies: {
        getAll() {
          return request.cookies.getAll();
        },

        setAll(cookiesToSet, headers) {
          cookiesToSet.forEach(({ name, value }) => {
            request.cookies.set(name, value);
          });

          cookiesToSet.forEach(({ name, value, options }) => {
            authResponse.cookies.set(name, value, options);
          });

          Object.entries(headers ?? {}).forEach(
            ([name, value]) => {
              authResponse.headers.set(name, value);
            }
          );
        },
      },
    });

    const { data, error } = await supabase.auth.getClaims();

    authenticated = !error && Boolean(data?.claims?.sub);
  }

  // Conservar la internacionalizacion.

  let response = handleI18nRouting(request);

  // Redirigir visitantes sin sesion en rutas privadas.

  if (
    isPrivateRoute &&
    !authenticated &&
    !response.headers.has('location')
  ) {
    const redirectResponse = NextResponse.redirect(
      new URL(`/${locale}/login`, request.url),
      303
    );

    response.cookies.getAll().forEach((cookie) => {
      redirectResponse.cookies.set(cookie);
    });

    response = redirectResponse;
  }

  // Conservar las cookies renovadas por Supabase.

  authResponse.cookies.getAll().forEach((cookie) => {
    response.cookies.set(cookie);
  });

  for (const header of ['Cache-Control', 'Expires', 'Pragma']) {
    const value = authResponse.headers.get(header);

    if (value) {
      response.headers.set(header, value);
    }
  }

  // No almacenar respuestas privadas en caches compartidas.

  if (hasAuthCookie || isPrivateRoute || isAuthRoute) {
    response.headers.set(
      'Cache-Control',
      'private, no-store, max-age=0'
    );
  }

  return response;
}

export const config = {
  matcher: [
    '/((?!api|auth|trpc|_next|_vercel|avatars|img|.*\\..*).*)',
  ],
};

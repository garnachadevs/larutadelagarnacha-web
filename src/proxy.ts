import createMiddleware from 'next-intl/middleware';

export default createMiddleware({
  locales: ['es', 'en'],
  defaultLocale: 'es'
});

export const config = {
  // Excluye api, _next, _vercel, carpetas estáticas (avatars, img) y cualquier archivo con extensión (.svg, .png, etc.)
  matcher: ['/((?!api|trpc|_next|_vercel|avatars|img|.*\\..*).*)']
};
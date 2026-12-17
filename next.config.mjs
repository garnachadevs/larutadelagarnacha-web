
import createNextIntlPlugin from 'next-intl/plugin';
import { fileURLToPath } from 'node:url';

const withNextIntl = createNextIntlPlugin();

// Obtener el dominio de nuestro proyecto Supabase.

const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;

if (!supabaseUrl) {
  throw new Error(
    'Falta NEXT_PUBLIC_SUPABASE_URL en las variables de entorno.'
  );
}

const supabaseHostname = new URL(supabaseUrl).hostname;

/** @type {import('next').NextConfig} */
const mobileTestOrigin = process.env.LRG_MOBILE_TEST_ORIGIN;

const mobileTestEnabled =
  process.env.NODE_ENV === 'development' &&
  process.env.LRG_LOCAL_AUTH_TEST === 'true' &&
  (
    supabaseUrl === 'http://127.0.0.1:54321' ||
    supabaseUrl === 'http://127.0.0.1:54321/'
  );

let mobileTestHostname;

if (mobileTestEnabled && mobileTestOrigin) {
  const origin = new URL(mobileTestOrigin);

  if (
    origin.protocol !== 'https:' ||
    !origin.hostname.endsWith('.ts.net') ||
    origin.username ||
    origin.password ||
    origin.port ||
    origin.pathname !== '/' ||
    origin.search ||
    origin.hash
  ) {
    throw new Error('Origen movil de prueba no autorizado');
  }

  mobileTestHostname = origin.hostname;
}

/** Configuracion de Next.js */
const nextConfig = {
  poweredByHeader: false,

  // El limite extra de multipart solo existe en desarrollo local.
  ...(mobileTestEnabled
    ? {
        ...(mobileTestHostname ? { allowedDevOrigins: [mobileTestHostname] } : {}),
        experimental: {
          serverActions: {
            bodySizeLimit: '6mb',
            ...(mobileTestHostname ? { allowedOrigins: [mobileTestHostname] } : {}),
          },
        },
      }
    : {}),

  turbopack: {
    root: fileURLToPath(new URL('.', import.meta.url)),
  },

  images: {
    formats: ['image/webp'],

    remotePatterns: [
      {
        protocol: 'https',
        hostname: 'images.unsplash.com',
        port: '',
        pathname: '/photo-*',
      },
      {
        protocol: 'https',
        hostname: 'i.ytimg.com',
        port: '',
        pathname: '/vi/**',
        search: '',
      },
      {
        protocol: 'https',
        hostname: 'upload.wikimedia.org',
        port: '',
        pathname: '/wikipedia/commons/1/18/Victoria_cerveza_logo.png',
        search: '',
      },

      // Fotografias del catalogo en Supabase.

      {
        protocol: 'https',
        hostname: supabaseHostname,
        port: '',
        pathname: '/storage/v1/object/public/productos/**',
        search: '',
      },
    ],
  },
};

export default withNextIntl(nextConfig);

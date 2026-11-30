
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
const nextConfig = {
  poweredByHeader: false,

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

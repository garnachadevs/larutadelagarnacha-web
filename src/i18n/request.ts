import {getRequestConfig} from 'next-intl/server';
 
export default getRequestConfig(async ({ requestLocale }) => {
  // 1. En las versiones más nuevas de Next.js, el locale viene como Promesa en "requestLocale"
  let locale = await requestLocale;
 
  // 2. Si la ruta está vacía o el idioma no es válido, obligamos a cargar 'es' en lugar de dar 404
  if (!locale || !['es', 'en'].includes(locale)) {
    locale = 'es';
  }
 
  return {
    locale, // Regresamos el idioma validado
    messages: (await import(`../../messages/${locale}.json`)).default
  };
});
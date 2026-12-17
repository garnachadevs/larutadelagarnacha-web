import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import ts from 'typescript';
import sharp from 'sharp';

// Pruebas aisladas del codigo real, sin Supabase ni peticiones de red.
// Transpilar los modulos server-only para ejecutarlos fuera de Next.js.
const root = process.cwd();
const dir = mkdtempSync(join(root, '.lrg-image-qa-'));
const originalFetch = globalThis.fetch;
const originalUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
const modules = {
  'product-image-rules': 'src/lib/product-image-rules.ts',
  'product-image-url': 'src/lib/product-image-url.ts',
  'product-image-processing': 'src/lib/product-image-processing.ts',
  'route': 'src/app/api/catalog/product-images/[productId]/[file]/route.ts',
};

function compile(name, path) {
  const source = readFileSync(join(root, path), 'utf8')
    .replace(/^import 'server-only';\s*/m, '')
    .replace(/from '@\/lib\/(product-image-[a-z-]+)'/g, "from './$1.mjs'");
  const result = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
    reportDiagnostics: true,
  });
  assert.equal(result.diagnostics?.filter(d => d.category === ts.DiagnosticCategory.Error).length ?? 0, 0);
  writeFileSync(join(dir, name + '.mjs'), result.outputText);
}

async function load(name) {
  return import(pathToFileURL(join(dir, name + '.mjs')).href);
}

try {
  for (const [name, path] of Object.entries(modules)) compile(name, path);
  const rules = await load('product-image-rules');
  const urls = await load('product-image-url');
  const { prepareProductImage } = await load('product-image-processing');
  const { GET } = await load('route');
  const productId = '11111111-1111-4111-8111-111111111111';
  const file = '22222222-2222-4222-8222-222222222222.webp';
  const path = productId + '/' + file;
  assert(rules.isProductImagePath(productId, path));
  for (const bad of ['../' + file, path + '?a=1', path + '/extra', 'https://example.com/' + file,
    productId + '/photo.webp', productId + '/%2e%2e.webp', path.replace('.webp', '.png')]) {
    assert(!rules.isProductImagePath(productId, bad));
  }
  process.env.NEXT_PUBLIC_SUPABASE_URL = 'http://127.0.0.1:54321';
  assert.equal(urls.localProductImageSrc(productId, path), '/api/catalog/product-images/' + path);
  assert.equal(urls.localProductImageSrc(productId, '../' + file), null);
  console.log('OK: Rutas de catalogo exactas, sin URL externa ni recorrido de directorios');

  const image = { create: { width: 2000, height: 1000, channels: 3, background: '#f97316' } };
  const inputs = [
    ['jpeg', await sharp(image).jpeg().withMetadata({orientation: 6}).toBuffer()],
    ['png', await sharp(image).png().toBuffer()],
    ['webp', await sharp(image).webp().toBuffer()],
  ];
  let webp;
  for (const [format, bytes] of inputs) {
    const output = await prepareProductImage(new File([bytes], 'ignored.' + format, { type: 'image/' + format }));
    assert(output && output.length <= rules.PRODUCT_IMAGE_OUTPUT_LIMIT);
    const metadata = await sharp(output).metadata();
    assert.equal(metadata.format, 'webp');
    assert.equal(Math.max(metadata.width, metadata.height), 1600);
    assert.equal(metadata.exif, undefined);
    assert.equal(metadata.orientation, undefined);
    if (format === 'jpeg') assert.equal(metadata.height, 1600);
    webp = output;
  }
  console.log('OK: JPEG, PNG y WebP convertidos; orientacion, dimensiones y metadatos verificados');

  for (const bad of [
    new File([inputs[0][1]], 'wrong.png', {type:'image/png'}),
    new File(['<svg xmlns="http://www.w3.org/2000/svg"/>'], 'fake.webp', {type:'image/webp'}),
    new File([inputs[0][1].subarray(0, 15)], 'truncated.jpg', {type:'image/jpeg'}),
    new File([Buffer.alloc(rules.PRODUCT_IMAGE_INPUT_LIMIT + 1)], 'big.webp', {type:'image/webp'}),
    new File([], 'empty.png', {type:'image/png'}),
  ]) assert.equal(await prepareProductImage(bad), null);
  const wide = await sharp({ create: { width: 10001, height: 1, channels: 3, background: 'white' } }).png().toBuffer();
  assert.equal(await prepareProductImage(new File([wide], 'wide.png', {type:'image/png'})), null);
  console.log('OK: MIME falso, SVG, corrupcion, tamano y dimensiones rechazados');

  let calls = 0;
  const response = (bytes, type = 'image/webp') => new Response(bytes, {headers:{'content-type':type}});
  globalThis.fetch = async (url, options) => {
    calls++;
    assert.equal(url, 'http://127.0.0.1:54321/storage/v1/object/public/productos/' + path);
    assert.equal(options.redirect, 'error');
    assert.equal(options.cache, 'no-store');
    assert.equal(options.headers, undefined);
    return response(webp);
  };
  const req = new Request('http://localhost:3000/api/catalog/product-images/' + path);
  const call = (p, f) => GET(req, {params:Promise.resolve({productId:p,file:f})});
  assert.equal((await call(productId, '../'+file)).status, 404);
  assert.equal(calls, 0);
  const valid = await call(productId, file);
  assert.equal(valid.status, 200);
  assert.equal(valid.headers.get('content-type'), 'image/webp');
  assert.equal(valid.headers.get('x-content-type-options'), 'nosniff');
  assert(Buffer.from(await valid.arrayBuffer()).equals(webp));
  assert.equal(calls, 1);
  globalThis.fetch = async () => response(webp, 'text/html');
  assert.equal((await call(productId, file)).status, 404);
  globalThis.fetch = async () => response(new Uint8Array(rules.PRODUCT_IMAGE_OUTPUT_LIMIT + 1));
  assert.equal((await call(productId, file)).status, 404);
  globalThis.fetch = async () => { throw new Error('No se debe consultar una URL de produccion'); };
  process.env.NEXT_PUBLIC_SUPABASE_URL = 'https://example.invalid';
  assert.equal(urls.localProductImageSrc(productId, path), null);
  assert.equal((await call(productId, file)).status, 404);
  console.log('OK: Ruta local limitada, MIME, limite de respuesta y bloqueo fuera del entorno local');
  console.log('OK: TODAS LAS PRUEBAS AISLADAS DE IMAGENES SUPERADAS');
} finally {
  globalThis.fetch = originalFetch;
  if (originalUrl === undefined) delete process.env.NEXT_PUBLIC_SUPABASE_URL;
  else process.env.NEXT_PUBLIC_SUPABASE_URL = originalUrl;
  rmSync(dir, {recursive:true, force:true});
}

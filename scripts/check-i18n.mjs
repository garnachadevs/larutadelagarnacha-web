import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

function flatten(value, path = '', map = new Map()) {
  if (typeof value === 'string') {
    if (!value.trim()) throw new Error(`Empty message: ${path}`);
    map.set(path, value);
  } else if (value && typeof value === 'object' && !Array.isArray(value)) {
    for (const [key, child] of Object.entries(value)) {
      if (!key || key.includes('.')) throw new Error(`Invalid key: ${path}.${key}`);
      flatten(child, path ? `${path}.${key}` : key, map);
    }
  } else throw new Error(`Invalid message type: ${path}`);
  return map;
}
const read = lang => flatten(JSON.parse(readFileSync(fileURLToPath(new URL(`../messages/${lang}.json`, import.meta.url)), 'utf8')));
const es = read('es');
const en = read('en');
const missingEn = [...es.keys()].filter(key => !en.has(key));
const missingEs = [...en.keys()].filter(key => !es.has(key));
if (missingEn.length || missingEs.length) {
  console.error('Missing EN:', missingEn, '\nMissing ES:', missingEs);
  process.exitCode = 1;
} else console.log(`OK: ${es.size} matching non-empty message keys per language.`);

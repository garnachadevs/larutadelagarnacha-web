'use client';
import { useTranslations } from 'next-intl';
import type { ShippingAddress } from '@/types/shipping.types';

const fields = [
  { name: 'destinatario', max: 120, auto: 'name' },
  { name: 'telefono', max: 10, auto: 'tel-national', pattern: '[0-9]{10}' },
  { name: 'codigo_postal', max: 5, auto: 'postal-code', pattern: '[0-9]{5}' },
  { name: 'estado', max: 120, auto: 'address-level1' },
  { name: 'municipio', max: 120, auto: 'address-level2' },
  { name: 'colonia', max: 120, auto: 'address-level3' },
  { name: 'calle', max: 120, auto: 'address-line1' },
  { name: 'numero_exterior', max: 30 },
  { name: 'numero_interior', max: 30, optional: true },
  { name: 'referencias', max: 250, optional: true },
] as const satisfies ReadonlyArray<{ name: keyof ShippingAddress; max: number; auto?: string; pattern?: string; optional?: boolean }>;

export function readShippingAddress(form: FormData): ShippingAddress {
  const value = (key: string) => String(form.get(key) ?? '').trim();
  return { destinatario: value('destinatario'), telefono: value('telefono'), codigo_postal: value('codigo_postal'),
    estado: value('estado'), municipio: value('municipio'), colonia: value('colonia'), calle: value('calle'),
    numero_exterior: value('numero_exterior'), numero_interior: value('numero_interior'), referencias: value('referencias'), pais: 'MX' };
}
export default function ShippingAddressFields() {
  const t = useTranslations('Shipping');
  return <fieldset className="space-y-3 rounded-xl border border-zinc-200 p-4">
    <legend className="px-2 font-bold">{t('addressTitle')}</legend>
    <p className="text-xs text-zinc-600">{t('addressNotice')}</p>
    <div className="grid gap-3 sm:grid-cols-2">
      {fields.map(field => <label key={field.name} className="block text-sm font-medium">
        {t(`fields.${field.name}`)}{'optional' in field && field.optional ? ` (${t('optional')})` : ''}
        <input name={field.name} maxLength={field.max} required={!('optional' in field && field.optional)}
          autoComplete={'auto' in field ? field.auto : 'off'}
          inputMode={'pattern' in field ? 'numeric' : 'text'} pattern={'pattern' in field ? field.pattern : undefined}
          className="mt-1 w-full rounded-lg border border-zinc-300 bg-white p-2 text-zinc-900" />
      </label>)}
    </div>
    <p className="text-sm font-medium">{t('country')}</p>
  </fieldset>;
}

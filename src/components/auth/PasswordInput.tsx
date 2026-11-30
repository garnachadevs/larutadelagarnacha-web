"use client";

import { useState, type ComponentPropsWithoutRef } from 'react';
import { Eye, EyeOff } from 'lucide-react';

type Props = Omit<ComponentPropsWithoutRef<'input'>, 'type'> & {
  isEn: boolean;
};

export default function PasswordInput({ isEn, className = '', ...props }: Props) {
  const [visible, setVisible] = useState(false);
  const label = visible
    ? (isEn ? 'Hide password' : 'Ocultar contraseña')
    : (isEn ? 'Show password' : 'Mostrar contraseña');

  return (
    <div className="relative">
      <input {...props} type={visible ? 'text' : 'password'} className={`${className} pr-12`} />
      <button
        type="button"
        aria-label={label}
        aria-pressed={visible}
        title={label}
        onClick={() => setVisible((value) => !value)}
        className="absolute right-1 top-1/2 -translate-y-1/2 flex h-10 w-10 items-center justify-center rounded-lg text-zinc-500 hover:text-orange-600 focus-visible:outline-2 focus-visible:outline-orange-500"
      >
        {visible ? <EyeOff className="h-5 w-5" aria-hidden="true" /> : <Eye className="h-5 w-5" aria-hidden="true" />}
      </button>
    </div>
  );
}

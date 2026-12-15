'use client';

import { QRCodeSVG } from 'qrcode.react';

interface Props {
  code: string;
  label: string;
}

export default function AccessQRCode({ code, label }: Props) {
  if (!/^[0-9a-f]{64}$/.test(code)) {
    return null;
  }

  return (
    <div className="inline-flex rounded-2xl border border-zinc-200 bg-white p-3 shadow-sm">
      <QRCodeSVG
        value={code}
        size={224}
        level="M"
        marginSize={4}
        bgColor="#FFFFFF"
        fgColor="#000000"
        title={label}
        className="h-auto max-w-full"
      />
    </div>
  );
}

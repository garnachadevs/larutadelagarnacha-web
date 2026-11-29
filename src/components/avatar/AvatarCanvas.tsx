"use client";

import React from "react";
import { AvatarConfig } from "./avatarConstants";
import Image from 'next/image';

interface AvatarCanvasProps {
  config: AvatarConfig;
  className?: string;
}

export default function AvatarCanvas({
  config,
  className = "w-48 h-48",
}: AvatarCanvasProps) {
  const getFilterStyle = (grados: number): React.CSSProperties => ({
    filter:
      grados !== 0
        ? `sepia(0.3) saturate(1.5) hue-rotate(${grados}deg)`
        : "none",
  });

  return (
    <div
      className={`relative rounded-full overflow-hidden bg-white border border-neutral-200 ${className}`}
    >
      {config.cuerpo !== "none" && (
        <Image
          src={`/avatars/${config.cuerpo}.svg`}
          alt="Cuerpo"
          fill
          unoptimized
          sizes="192px"
          style={getFilterStyle(config.colorCuerpo)}
          className="absolute inset-0 w-full h-full object-contain z-10 transition-all duration-300 pointer-events-none"
        />
      )}

      {config.ropa !== "none" && (
        <Image
          src={`/avatars/${config.ropa}.svg`}
          alt="Ropa"
          fill
          unoptimized
          sizes="192px"
          style={getFilterStyle(config.colorRopa)}
          className="absolute inset-0 w-full h-full object-contain z-20 transition-all duration-300 pointer-events-none"
        />
      )}

      {config.cabello !== "none" && (
        <Image
          src={`/avatars/${config.cabello}.svg`}
          alt="Cabello"
          fill
          unoptimized
          sizes="192px"
          style={getFilterStyle(config.colorCabello)}
          className="absolute inset-0 w-full h-full object-contain z-30 transition-all duration-300 pointer-events-none"
        />
      )}
    </div>
  );
}
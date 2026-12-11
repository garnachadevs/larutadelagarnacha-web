"use client";
import { useTranslations } from "next-intl";
import Image from 'next/image';
import React, { useState } from "react";
import {
  AvatarConfig,
  CategoriaAvatar,
  OPCIONES_AVATAR,
  COLORES_PRUEBA,
} from "./avatarConstants";

interface AvatarControlsProps {
  config: AvatarConfig;
  onChange: (newConfig: AvatarConfig) => void;
}

export default function AvatarControls({
  config,
  onChange,
}: AvatarControlsProps) {
  const t = useTranslations("Avatar");
  const [pestañaActiva, setPestañaActiva] =
    useState<CategoriaAvatar>("cabello");

  const manejarSeleccion = (categoria: CategoriaAvatar, id: string) => {
    onChange({ ...config, [categoria]: id });
  };

  const manejarColor = (grados: number) => {
    const llaveColor =
      pestañaActiva === "cuerpo"
        ? "colorCuerpo"
        : pestañaActiva === "cabello"
        ? "colorCabello"
        : "colorRopa";
    onChange({ ...config, [llaveColor]: grados });
  };

  const colorActual =
    pestañaActiva === "cuerpo"
      ? config.colorCuerpo
      : pestañaActiva === "cabello"
      ? config.colorCabello
      : config.colorRopa;

  return (
    <div className="flex-1 flex flex-col bg-white">
      {/* Pestañas de Navegación */}
      <div className="flex space-x-2 mb-4 px-4 pt-4">
        {(Object.keys(OPCIONES_AVATAR) as CategoriaAvatar[]).map((tab) => (
          <button
            key={tab}
            type="button"
            aria-pressed={pestañaActiva === tab}
            onClick={() => setPestañaActiva(tab)}
            className={`px-4 py-2 rounded-full text-sm font-semibold capitalize transition-colors ${
              pestañaActiva === tab
                ? "bg-orange-500 text-white shadow-md shadow-orange-500/20"
                : "bg-neutral-100 text-neutral-600 hover:bg-neutral-200"
            }`}
          >
            {t(`categories.${tab}`)}
          </button>
        ))}
      </div>

      {/* Grid de Opciones */}
      <div className="grid grid-cols-4 gap-3 px-4 h-32 overflow-y-auto content-start border-b border-neutral-100 pb-4">
        {OPCIONES_AVATAR[pestañaActiva].map((opt) => (
          <button
            key={opt.id}
            type="button"
            aria-pressed={config[pestañaActiva] === opt.id}
            onClick={() => manejarSeleccion(pestañaActiva, opt.id)}
            className={`p-2 rounded-xl border-2 transition-all ${
              config[pestañaActiva] === opt.id
                ? "border-orange-500 bg-orange-50"
                : "border-neutral-100 bg-white hover:border-orange-300"
            } flex flex-col items-center justify-center gap-1`}
          >
            <div className="w-10 h-10 bg-neutral-100 rounded-full overflow-hidden flex items-center justify-center">
              {opt.id === "none" ? (
                <span className="text-xs">🚫</span>
              ) : (
                <Image
                  src={`/avatars/${opt.id}.svg`}
                  width={40}
                  height={40}
                  unoptimized
                  className="w-full h-full object-contain"
                  alt=""
                  />
              )}
            </div>
            <span className="text-[10px] text-neutral-600 truncate w-full text-center">
              {t(`options.${pestañaActiva}.${opt.id}`)}
            </span>
          </button>
        ))}
      </div>

      {/* Selector de Colores Dinámico */}
      <div className="px-4 py-3 flex items-center gap-3 bg-white">
        <span className="text-xs font-semibold text-neutral-400 uppercase tracking-wider">
          {t("tint")}
        </span>
        <div className="flex gap-2">
          {COLORES_PRUEBA.map((color) => (
            <button
              key={color.valor}
              type="button"
              aria-label={t("colorOption", { value: color.valor })}
              aria-pressed={colorActual === color.valor}
              onClick={() => manejarColor(color.valor)}
              className={`w-8 h-8 rounded-full ${
                color.valor === 0 ? "bg-neutral-200" : color.claseBg
              } transition-all ${
                colorActual === color.valor
                  ? "ring-2 ring-offset-2 ring-orange-500 scale-110"
                  : "border border-neutral-200 hover:scale-105"
              }`}
            />
          ))}
        </div>
      </div>
    </div>
  );
}
// src/components/avatar/AvatarBuilder.tsx
"use client";
import { useTranslations } from "next-intl";

import { useState } from "react";
import { motion } from "framer-motion";
import { AvatarConfig } from "./avatarConstants";
import AvatarCanvas from "./AvatarCanvas";
import AvatarControls from "./AvatarControls";

interface AvatarBuilderProps {
  initialConfig: AvatarConfig;
  onSave: (newConfig: AvatarConfig) => void;
  onClose: () => void;
}

export default function AvatarBuilder({ initialConfig, onSave, onClose }: AvatarBuilderProps) {
  const t = useTranslations("Avatar");
  const [config, setConfig] = useState<AvatarConfig>(initialConfig);

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/40 backdrop-blur-sm p-4">
      <motion.div 
        initial={{ opacity: 0, scale: 0.95 }}
        animate={{ opacity: 1, scale: 1 }}
        exit={{ opacity: 0, scale: 0.95 }}
        className="bg-white rounded-3xl overflow-hidden w-full max-w-md shadow-2xl border border-neutral-200 flex flex-col"
      >
        {/* Cabecera */}
        <div className="flex justify-between items-center p-4 border-b border-neutral-100">
          <h2 className="text-xl font-bold text-neutral-900">{t("title")}</h2>
          <button type="button" aria-label={t("close")} onClick={onClose} className="text-neutral-400 hover:text-neutral-900 transition-colors">
            ✕
          </button>
        </div>

        {/* Lienzo Visual */}
        <div className="bg-orange-50/50 py-8 flex justify-center items-center border-b border-neutral-100">
          <AvatarCanvas config={config} className="w-48 h-48 shadow-sm" />
        </div>

        {/* Controles de Selección */}
        <AvatarControls config={config} onChange={setConfig} />

        {/* Footer y Guardado */}
        <div className="p-4 border-t border-neutral-100 bg-neutral-50">
          <button 
            type="button"
            onClick={() => onSave(config)}
            className="w-full py-3 bg-orange-500 hover:bg-orange-600 text-white font-bold rounded-xl transition-colors shadow-lg shadow-orange-500/30"
          >
            {t("save")}
          </button>
        </div>
      </motion.div>
    </div>
  );
}
"use client";

import { useState } from "react";
import { motion, AnimatePresence } from "framer-motion";
import { User, Package, Phone, Mail, Shield } from "lucide-react";
import { useTranslations } from "next-intl";
import { mockUsuarioGarnachero, mockHistorialPedidos } from "@/utils/mockData";
import AvatarBuilder from "@/components/avatar/AvatarBuilder";
import AvatarCanvas from "@/components/avatar/AvatarCanvas";
import { AvatarConfig } from "@/components/avatar/avatarConstants";

export default function MiCuentaPage() {
  const t = useTranslations("AccountPage");

  const usuario = mockUsuarioGarnachero;
  const pedidosRecientes = mockHistorialPedidos.slice(0, 2);

  const [isAvatarModalOpen, setIsAvatarModalOpen] = useState(false);
  const [avatarConfig, setAvatarConfig] = useState<AvatarConfig>({
    cuerpo: "avatar1",
    cabello: "cabello1",
    ropa: "playera1",
    colorCuerpo: 0,
    colorCabello: 0,
    colorRopa: 0,
  });

  const handleGuardarAvatar = (nuevaConfig: AvatarConfig) => {
    setAvatarConfig(nuevaConfig);
    setIsAvatarModalOpen(false);
  };

  return (
    <div className="space-y-6">
      
      {/* Título de la página */}
      <motion.div 
        initial={{ opacity: 0, y: -20 }}
        animate={{ opacity: 1, y: 0 }}
      >
        <h1 className="text-3xl font-bold text-neutral-900">
          {t("greeting", { name: usuario.nombre ?? "Garnachero" })} 🌮
        </h1>
        <p className="text-neutral-500 mt-1">{t("subtitle")}</p>
      </motion.div>

      {/* Grid del contenido */}
      <div className="grid grid-cols-1 xl:grid-cols-3 gap-6">
        
        {/* Tarjeta 1: Avatar */}
        <motion.div 
          initial={{ opacity: 0, scale: 0.95 }}
          animate={{ opacity: 1, scale: 1 }}
          transition={{ delay: 0.1 }}
          className="col-span-1 bg-white border border-neutral-200 rounded-3xl p-6 flex flex-col items-center text-center shadow-sm"
        >
          <div 
            className="relative mb-4 group cursor-pointer rounded-full border-4 border-orange-500/30 transition-transform hover:scale-105"
            onClick={() => setIsAvatarModalOpen(true)}
          >
            <AvatarCanvas config={avatarConfig} className="w-32 h-32" />
            <div className="absolute inset-0 bg-black/40 rounded-full opacity-0 group-hover:opacity-100 transition-opacity z-50 flex items-center justify-center">
              <span className="text-white text-xs font-semibold">{t("editAvatar")}</span>
            </div>
          </div>
          
          <h2 className="text-xl font-bold text-neutral-900">
            {usuario.nombre} {usuario.apellido}
          </h2>
          <p className="text-sm text-neutral-500 mt-1">
            {t("memberSince", { year: new Date(usuario.fecha_creacion).getFullYear() })}
          </p>
        </motion.div>

        {/* Tarjeta 2: Datos */}
        <motion.div 
          initial={{ opacity: 0, scale: 0.95 }}
          animate={{ opacity: 1, scale: 1 }}
          transition={{ delay: 0.2 }}
          className="col-span-1 xl:col-span-2 bg-white border border-neutral-200 rounded-3xl p-6 shadow-sm flex flex-col"
        >
          <div className="flex justify-between items-center mb-6">
            <h3 className="text-lg font-bold flex items-center gap-2 text-neutral-900">
              <User className="w-5 h-5 text-orange-500" />
              {t("yourData")}
            </h3>
            <button className="text-sm text-orange-500 hover:text-orange-600 font-semibold transition-colors">
              {t("edit")}
            </button>
          </div>
          
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-6 flex-1 content-start">
            <div className="space-y-1">
              <p className="text-xs text-neutral-500 flex items-center gap-1">
                <Mail className="w-3 h-3" /> {t("emailLabel")}
              </p>
              <p className="font-medium text-neutral-800">lalo@larutadelagarnacha.mx</p>
            </div>
            <div className="space-y-1">
              <p className="text-xs text-neutral-500 flex items-center gap-1">
                <Phone className="w-3 h-3" /> {t("phoneLabel")}
              </p>
              <p className="font-medium text-neutral-800">
                {usuario.telefono || t("phoneFallback")}
              </p>
            </div>
            <div className="space-y-1">
              <p className="text-xs text-neutral-500 flex items-center gap-1">
                <Shield className="w-3 h-3" /> {t("userIdLabel")}
              </p>
              <p className="font-medium text-neutral-800">#{usuario.wp_usuario_id}</p>
            </div>
          </div>
        </motion.div>

        {/* Tarjeta 3: Pedidos */}
        <motion.div 
          initial={{ opacity: 0, y: 20 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ delay: 0.3 }}
          className="col-span-1 xl:col-span-3 bg-white border border-neutral-200 rounded-3xl p-6 shadow-sm"
        >
          <div className="flex justify-between items-center mb-6">
            <h3 className="text-lg font-bold flex items-center gap-2 text-neutral-900">
              <Package className="w-5 h-5 text-orange-500" />
              {t("recentOrders")}
            </h3>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            {pedidosRecientes.map((pedido) => {
              const isCompleted = pedido.estado === "completado";
              const statusLabel =
                pedido.estado === "completado"
                  ? t("statusCompleted")
                  : pedido.estado === "pendiente"
                  ? t("statusPending")
                  : pedido.estado;

              return (
                <div
                  key={pedido.id}
                  className="p-4 rounded-2xl border border-neutral-100 bg-neutral-50/80 flex justify-between items-center transition-colors hover:border-orange-200"
                >
                  <div className="flex flex-col">
                    <span className="font-bold text-sm text-neutral-900">{pedido.id}</span>
                    <span className="text-xs text-neutral-500 capitalize">
                      {pedido.tipo_pedido.replace("_", " ")}
                    </span>
                  </div>
                  <div className="flex flex-col items-end">
                    <span className="font-bold text-orange-500">${pedido.total_pagado} MXN</span>
                    <span
                      className={`text-xs px-2 py-1 rounded-full mt-1 ${
                        isCompleted
                          ? "bg-green-100 text-green-700"
                          : "bg-yellow-100 text-yellow-700"
                      }`}
                    >
                      {statusLabel}
                    </span>
                  </div>
                </div>
              );
            })}
          </div>
        </motion.div>

      </div>

      <AnimatePresence>
        {isAvatarModalOpen && (
          <AvatarBuilder 
            initialConfig={avatarConfig}
            onClose={() => setIsAvatarModalOpen(false)}
            onSave={handleGuardarAvatar}
          />
        )}
      </AnimatePresence>
    </div>
  );
}
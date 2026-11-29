"use client";

import React from "react";
import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { Package, ArrowLeft } from "lucide-react";
import { mockHistorialPedidos } from "@/utils/mockData";

export default function MisPedidosPage() {
  const t = useTranslations("AccountPage");
  const locale = useLocale();

  const pedidos = Array.isArray(mockHistorialPedidos) ? mockHistorialPedidos : [];

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
        <div>
          <h1 className="text-3xl font-bold text-neutral-900 flex items-center gap-2">
            <Package className="w-7 h-7 text-orange-500" />
            <span>{t("myOrders")}</span>
          </h1>
          <p className="text-neutral-500 mt-1">{t("recentOrders")}</p>
        </div>

        <Link
          href={`/${locale}/mi-cuenta`}
          className="inline-flex items-center gap-2 text-sm font-semibold text-orange-500 hover:text-orange-600 transition-colors"
        >
          <ArrowLeft className="w-4 h-4" />
          <span>{t("myAccount")}</span>
        </Link>
      </div>

      <div className="bg-white border border-neutral-200 rounded-3xl p-6 shadow-sm space-y-4">
        {pedidos.map((pedido) => {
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
                  {String(pedido.tipo_pedido || "").replace("_", " ")}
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
    </div>
  );
}
"use client";
import Image from 'next/image';
import React, { useEffect, useRef, useState, useCallback } from "react";
import { useLocale, useTranslations } from "next-intl";
import {
  ArrowUpRight,
  ChevronLeft,
  ChevronRight,
  Clock,
} from "lucide-react";

type TourKey =
  | "centro-historico"
  | "merced-jamaica"
  | "tepito"
  | "coyoacan"
  | "narvarte"
  | "ultimate-taco";

interface TourStop {
  name: string;
  specialty: string;
}

interface MotionTour {
  id: TourKey;
  title: string;
  price: number;
  hours: number;
  description: string;
  image: string;
  accentColor: string;
  stops: TourStop[];
}

const TOUR_META: Array<{
  id: TourKey;
  price: number;
  hours: number;
  image: string;
  accentColor: string;
}> = [
  {
    id: "centro-historico",
    price: 1550,
    hours: 4,
    image: "/img/1.jpg",
    accentColor: "#f97316",
  },
  {
    id: "merced-jamaica",
    price: 1550,
    hours: 4,
    image: "/img/4.jpg",
    accentColor: "#ea580c",
  },
  {
    id: "tepito",
    price: 1550,
    hours: 4,
    image: "/img/2.jpg",
    accentColor: "#dc2626",
  },
  {
    id: "coyoacan",
    price: 1550,
    hours: 4,
    image: "/img/3.jpg",
    accentColor: "#d97706",
  },
  {
    id: "narvarte",
    price: 1550,
    hours: 4,
    image: "/img/5.jpg",
    accentColor: "#f97316",
  },
  {
    id: "ultimate-taco",
    price: 1550,
    hours: 5,
    image: "/img/6.jpg",
    accentColor: "#ea580c",
  },
];

function SplitText({ text, triggerKey }: { text: string; triggerKey: string }) {
  return (
    <span className="inline-block overflow-hidden align-bottom" aria-label={text}>
      {text.split("").map((char, index) => (
        <span
          key={`${triggerKey}-${index}`}
          className="animate-char-reveal"
          style={{ animationDelay: `${index * 22}ms` }}
        >
          {char === " " ? "\u00A0" : char}
        </span>
      ))}
    </span>
  );
}

function OdometerNumber({
  value,
  locale,
  prefix = "",
  suffix = "",
}: {
  value: number;
  locale: string;
  prefix?: string;
  suffix?: string;
}) {
  const formatted = value.toLocaleString(locale === "en" ? "en-US" : "es-MX");

  return (
    <span className="inline-flex items-baseline font-bold tabular-nums">
      {prefix && <span>{prefix}</span>}
      {formatted.split("").map((char, idx) => {
        if (!/\d/.test(char)) {
          return (
            <span key={`sep-${idx}`} className="mx-0.5">
              {char}
            </span>
          );
        }
        const digit = Number(char);
        return (
          <span
            key={`digit-${idx}`}
            className="relative inline-block h-[1.15em] w-[0.62em] overflow-hidden align-bottom"
          >
            <span
              className="flex flex-col transition-transform duration-500 ease-[cubic-bezier(0.22,1,0.36,1)]"
              style={{ transform: `translateY(-${digit * 10}%)` }}
            >
              {[0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => (
                <span key={n} className="flex h-[1.15em] items-center justify-center leading-none">
                  {n}
                </span>
              ))}
            </span>
          </span>
        );
      })}
      {suffix && <span className="ml-1 text-sm font-medium text-neutral-400">{suffix}</span>}
    </span>
  );
}

function MagneticButton({
  children,
  onClick,
  className = "",
}: {
  children: React.ReactNode;
  onClick?: () => void;
  className?: string;
}) {
  const btnRef = useRef<HTMLButtonElement | null>(null);
  const [offset, setOffset] = useState({ x: 0, y: 0 });

  const handlePointerMove = (e: React.PointerEvent<HTMLButtonElement>) => {
    if (e.pointerType !== "mouse" || !btnRef.current) return;
    const rect = btnRef.current.getBoundingClientRect();
    const relX = e.clientX - (rect.left + rect.width / 2);
    const relY = e.clientY - (rect.top + rect.height / 2);
    setOffset({ x: relX * 0.22, y: relY * 0.28 });
  };

  const handlePointerLeave = () => {
    setOffset({ x: 0, y: 0 });
  };

  return (
    <button
      ref={btnRef}
      type="button"
      onClick={onClick}
      onPointerMove={handlePointerMove}
      onPointerLeave={handlePointerLeave}
      style={{
        transform: `translate3d(${offset.x}px, ${offset.y}px, 0)`,
      }}
      className={`cursor-pointer transition-transform duration-200 ease-out will-change-transform ${className}`}
    >
      {children}
    </button>
  );
}

export function ToursMotionShowcase({
  onSelectTour,
}: {
  onSelectTour?: (tourId: string) => void;
}) {
  const t = useTranslations("ToursMotionShowcase");
  const locale = useLocale();

  const tours: MotionTour[] = TOUR_META.map((meta) => ({
    ...meta,
    title: t(`tours.${meta.id}.title`),
    description: t(`tours.${meta.id}.description`),
    stops: [
      {
        name: t(`tours.${meta.id}.stops.stop1Name`),
        specialty: t(`tours.${meta.id}.stops.stop1Specialty`),
      },
      {
        name: t(`tours.${meta.id}.stops.stop2Name`),
        specialty: t(`tours.${meta.id}.stops.stop2Specialty`),
      },
      {
        name: t(`tours.${meta.id}.stops.stop3Name`),
        specialty: t(`tours.${meta.id}.stops.stop3Specialty`),
      },
    ],
  }));

  const trackRef = useRef<HTMLDivElement | null>(null);
  const targetProgressRef = useRef(0);
  const smoothProgressRef = useRef(0);
  const isManualOverrideRef = useRef(false);
  const [smoothProgress, setSmoothProgress] = useState(0);
  const [activeIndex, setActiveIndex] = useState(0);

  const goToIndex = useCallback((index: number) => {
    const wrappedIndex =
      ((index % TOUR_META.length) + TOUR_META.length) % TOUR_META.length;
    const ratio = wrappedIndex / (TOUR_META.length - 1);
    isManualOverrideRef.current = true;
    targetProgressRef.current = ratio;
    setActiveIndex(wrappedIndex);

    setTimeout(() => {
      isManualOverrideRef.current = false;
    }, 600);
  }, []);

  useEffect(() => {
    let rafId = 0;

    const updateScrollTarget = () => {
      if (!trackRef.current || isManualOverrideRef.current) return;
      const rect = trackRef.current.getBoundingClientRect();
      const scrollableDistance = rect.height - window.innerHeight;
      if (scrollableDistance <= 0) return;

      const raw = -rect.top / scrollableDistance;
      targetProgressRef.current = Math.max(0, Math.min(1, raw));
    };

    const tick = () => {
      const current = smoothProgressRef.current;
      const target = targetProgressRef.current;
      const next = current + (target - current) * 0.12;

      if (Math.abs(next - current) > 0.0002) {
        smoothProgressRef.current = next;
        setSmoothProgress(next);

        if (!isManualOverrideRef.current) {
          const idx = Math.round(next * (TOUR_META.length - 1));
          setActiveIndex((prev) => (prev !== idx ? idx : prev));
        }
      }

      rafId = requestAnimationFrame(tick);
    };

    updateScrollTarget();
    window.addEventListener("scroll", updateScrollTarget, { passive: true });
    window.addEventListener("resize", updateScrollTarget);
    rafId = requestAnimationFrame(tick);

    return () => {
      window.removeEventListener("scroll", updateScrollTarget);
      window.removeEventListener("resize", updateScrollTarget);
      cancelAnimationFrame(rafId);
    };
  }, []);

  const activeTour = tours[activeIndex] ?? tours[0];
  const floatIndex = smoothProgress * (tours.length - 1);

  return (
    <div className="mt-16 border-t border-neutral-800 bg-neutral-950 text-white">
      <div ref={trackRef} className="relative h-[320vh]">
        <div className="sticky top-16 flex min-h-[calc(100vh-4rem)] flex-col justify-center overflow-hidden py-8">
          <div className="mx-auto mb-6 max-w-4xl px-4 sm:px-6 lg:px-8 text-center">
            <h3 className="text-3xl font-extrabold tracking-tight text-white sm:text-4xl">
              {t("heading")}
            </h3>
            <p className="mt-2 mx-auto max-w-2xl text-sm text-neutral-400 sm:text-base">
              {t("subtitle")}
            </p>
          </div>

          <div className="mx-auto grid w-full max-w-7xl grid-cols-1 items-center gap-10 px-4 sm:px-6 lg:grid-cols-12 lg:px-8">
            <div className="relative flex h-[380px] sm:h-[450px] flex-col items-center justify-center lg:col-span-5">
              <div
                className="pointer-events-none absolute h-72 w-72 rounded-full opacity-25 blur-3xl transition-colors duration-500"
                style={{ backgroundColor: activeTour.accentColor }}
              />

              {tours.map((tour, idx) => {
                const delta = idx - floatIndex;
                const absDelta = Math.abs(delta);
                if (absDelta > 2.4) return null;

                const translateX = delta * 155;
                const translateY = Math.pow(absDelta, 1.45) * 28;
                const rotate = delta * 9;
                const scale = Math.max(0.68, 1 - absDelta * 0.15);
                const opacity = Math.max(0, 1 - absDelta * 0.42);
                const zIndex = 30 - Math.round(absDelta * 10);

                return (
                  <div
                    key={tour.id}
                    onClick={() => goToIndex(idx)}
                    style={{
                      transform: `translate3d(${translateX}px, ${translateY}px, 0) rotate(${rotate}deg) scale(${scale})`,
                      opacity,
                      zIndex,
                    }}
                    className="absolute w-72 sm:w-80 cursor-pointer select-none overflow-hidden rounded-3xl border border-white/15 bg-neutral-900 shadow-2xl transition-shadow will-change-transform"
                  >
                    <div className="relative aspect-[4/5] w-full overflow-hidden bg-neutral-800">
                      <Image
                        src={tour.image}
                        alt={tour.title}
                        fill
                        sizes="(max-width: 1024px) 100vw, 50vw"
                        className="object-cover object-top"
                      />
                      <div className="absolute inset-0 bg-gradient-to-t from-black/80 via-transparent to-transparent" />
                      <div className="absolute bottom-4 left-4 right-4">
                        <p className="text-xl font-bold text-white">{tour.title}</p>
                      </div>
                    </div>
                  </div>
                );
              })}
            </div>

            <div className="flex flex-col justify-between rounded-3xl border border-neutral-800 bg-neutral-900/80 p-7 backdrop-blur-md sm:p-9 lg:col-span-7">
              <div>
                <div className="flex items-center justify-end">
                  <span className="inline-flex items-center gap-1.5 rounded-full bg-neutral-800 px-3.5 py-1 text-xs text-neutral-300">
                    <Clock className="h-3.5 w-3.5 text-orange-400" />
                    <OdometerNumber
                      value={activeTour.hours}
                      locale={locale}
                      suffix={t("hoursSuffix")}
                    />
                  </span>
                </div>

                <h4 className="mt-2 text-3xl font-black tracking-tight text-white sm:text-5xl">
                  <SplitText text={activeTour.title} triggerKey={`${locale}-${activeTour.id}`} />
                </h4>

                <p className="mt-3 text-sm leading-relaxed text-neutral-300 sm:text-base">
                  {activeTour.description}
                </p>

                <div className="mt-5 rounded-2xl border border-neutral-800 bg-neutral-950/70 p-4 sm:p-5">
                  <p className="mb-2 text-xs font-semibold uppercase tracking-wider text-neutral-400">
                    {t("stopsTitle")}
                  </p>

                  <ul className="divide-y divide-neutral-800/80">
                    {activeTour.stops.map((stop, stopIdx) => (
                      <li
                        key={`${activeTour.id}-stop-${stopIdx}`}
                        className="group flex items-center justify-between gap-4 py-2.5 text-sm transition-colors"
                      >
                        <span className="flex items-center gap-2 font-semibold text-neutral-200 group-hover:text-orange-400 transition-colors">
                          <span className="h-1.5 w-1.5 rounded-full bg-orange-500/70 group-hover:bg-orange-400 transition-colors" />
                          {stop.name}
                        </span>
                        <span className="text-xs text-neutral-400 text-right">
                          {stop.specialty}
                        </span>
                      </li>
                    ))}
                  </ul>
                </div>
              </div>

              <div className="mt-6 flex flex-wrap items-center justify-between gap-4 border-t border-neutral-800 pt-5">
                <div>
                  <span className="block text-xs text-neutral-400">{t("priceLabel")}</span>
                  <div className="text-2xl text-white sm:text-3xl">
                    <OdometerNumber
                      value={activeTour.price}
                      locale={locale}
                      prefix="$"
                      suffix="MXN"
                    />
                  </div>
                </div>

                <MagneticButton
                  onClick={() => onSelectTour?.(activeTour.id)}
                  className="inline-flex items-center gap-2 rounded-full bg-orange-500 px-7 py-3.5 text-sm font-bold text-white shadow-lg shadow-orange-500/25 hover:bg-orange-600"
                >
                  {t("ctaButton")}
                  <ArrowUpRight className="h-4 w-4" />
                </MagneticButton>
              </div>
            </div>
          </div>

          <div className="mt-6 flex items-center justify-center gap-4 px-4">
            <button
              type="button"
              onClick={() => goToIndex(activeIndex - 1)}
              aria-label={t("prevAria")}
              className="flex h-11 w-11 cursor-pointer items-center justify-center rounded-full border border-neutral-700 bg-neutral-900 text-white hover:border-orange-500 hover:text-orange-400 transition-colors"
            >
              <ChevronLeft className="h-5 w-5" />
            </button>

            <div className="flex items-center gap-2">
              {tours.map((tour, idx) => {
                const isActive = idx === activeIndex;
                return (
                  <button
                    key={tour.id}
                    type="button"
                    aria-label={t("viewAria", { title: tour.title })}
                    onClick={() => goToIndex(idx)}
                    className={`h-2.5 cursor-pointer rounded-full transition-all duration-300 ${
                      isActive
                        ? "w-9 bg-orange-500"
                        : "w-2.5 bg-neutral-700 hover:bg-neutral-500"
                    }`}
                  />
                );
              })}
            </div>

            <button
              type="button"
              onClick={() => goToIndex(activeIndex + 1)}
              aria-label={t("nextAria")}
              className="flex h-11 w-11 cursor-pointer items-center justify-center rounded-full border border-neutral-700 bg-neutral-900 text-white hover:border-orange-500 hover:text-orange-400 transition-colors"
            >
              <ChevronRight className="h-5 w-5" />
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}

export default ToursMotionShowcase;
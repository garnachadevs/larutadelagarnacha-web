'use client';

import React, { useState, useEffect } from 'react';
import { motion } from 'framer-motion';
import { useTranslations, useLocale } from 'next-intl';
import Link from 'next/link';
import { PlayCircle, Play } from 'lucide-react';
import {
  isYouTubeVideoItem,
  type YouTubeSearchResponse
} from '@/types/youtube.types';
import Image from 'next/image';

interface VideoItem {
  id: string;
  title: string;
  thumbnail: string;
  duration: string;
  url: string;
}

const CHANNEL_ID = 'UCUAQgUTv4-OiAClB1jYTPnA';

const FALLBACK_VIDEOS: VideoItem[] = [
  {
    id: 'T4mBE-nXVHg',
    title: 'Tamal CALLEJERO de $25 vs GOURMET de $350: ¿Vale la pena?',
    thumbnail: 'https://i.ytimg.com/vi/T4mBE-nXVHg/hqdefault.jpg',
    duration: '27:21',
    url: 'http://www.youtube.com/watch?v=T4mBE-nXVHg',
  },
  {
    id: '9igw5I1y9z4',
    title: 'Taco al PASTOR de $20 vs WAGYU de $195: ¿Vale la pena?',
    thumbnail: 'https://i.ytimg.com/vi/9igw5I1y9z4/hqdefault.jpg',
    duration: '27:28',
    url: 'http://www.youtube.com/watch?v=9igw5I1y9z4',
  },
  {
    id: 'ncOPd0Sps_c',
    title: 'TODOS los SABORES de OAXACA en un solo LUGAR',
    thumbnail: 'https://i.ytimg.com/vi/ncOPd0Sps_c/hqdefault.jpg',
    duration: '13:45',
    url: 'http://www.youtube.com/watch?v=ncOPd0Sps_c',
  },
  {
    id: 'kQAcWVSH2gg',
    title: 'La CHULADA de TACOS de BARRIO que me dejaron SIN PALABRAS | TODOS los del BARRIO los aman',
    thumbnail: 'https://i.ytimg.com/vi/kQAcWVSH2gg/hqdefault.jpg',
    duration: '09:25',
    url: 'http://www.youtube.com/watch?v=kQAcWVSH2gg',
  },
];

export const NotesSection: React.FC = () => {
  const t = useTranslations('Notes');
  const locale = useLocale();
  const [videos, setVideos] = useState<VideoItem[]>(FALLBACK_VIDEOS);

  useEffect(() => {
    const apiKey = process.env.NEXT_PUBLIC_YOUTUBE_API_KEY;
    if (!apiKey) return;

    let cancelled = false;

    const fetchLatestVideos = async () => {
      try {
        const res = await fetch(
          `https://www.googleapis.com/youtube/v3/search?key=${apiKey}&channelId=${CHANNEL_ID}&part=snippet,id&type=video&order=date&maxResults=4`
        );
        if (!res.ok) return;

        const data: YouTubeSearchResponse = await res.json();
        if (!cancelled && Array.isArray(data.items) && data.items.length > 0) {
          const mapped: VideoItem[] = data.items
            .filter(isYouTubeVideoItem)
            .slice(0, 4)
            .map((item) => {
              const videoId = item.id.videoId;
              return {
                id: videoId,
                title: item.snippet?.title ?? 'La Ruta de la Garnacha',
                thumbnail:
                  item.snippet?.thumbnails?.high?.url ||
                  `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`,
                duration: 'YT',
                url: `https://www.youtube.com/watch?v=${videoId}`,
              };
            });

          if (mapped.length > 0) {
            setVideos(mapped);
          }
        }
      } catch {
        // Mantiene FALLBACK_VIDEOS si falla la petición
      }
    };

    fetchLatestVideos();

    return () => {
      cancelled = true;
    };
  }, []);

  return (
    <section className="py-24 bg-neutral-800 text-white relative overflow-hidden border-t border-neutral-700">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">

        {/* ENCABEZADO TRADUCIDO */}
        <div className="flex flex-col md:flex-row justify-between items-end mb-16 gap-6">
          <div className="max-w-2xl">
            <span className="flex items-center gap-2 text-orange-400 font-bold uppercase tracking-wider text-sm mb-2">
              <Play className="w-5 h-5" />
              {t('tag')}
            </span>
            <h2 className="text-4xl md:text-5xl font-black text-white uppercase tracking-tight mb-4">
              {t('title')}
            </h2>
            <p className="text-lg text-neutral-300">
              {t('subtitle')}
            </p>
          </div>

          {/* BOTÓN ESCRITORIO -> LLEVA A LAS NOTAS GARNACHERAS */}
          <div className="hidden md:block shrink-0">
            <Link
              href={`/${locale}/notas`}
              className="inline-flex items-center gap-2 px-6 py-3 bg-red-600 text-white font-bold rounded-xl hover:bg-red-700 hover:shadow-lg hover:shadow-red-600/20 transition-all active:scale-95"
            >
              <Play className="w-5 h-5" />
              {t('button')}
            </Link>
          </div>
        </div>

        {/* 4 TARJETAS DE VIDEO SIN FECHA */}
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-6">
          {videos.slice(0, 4).map((video, index) => (
            <motion.a
              key={video.id}
              href={video.url}
              target="_blank"
              rel="noopener noreferrer"
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ duration: 0.5, delay: index * 0.1 }}
              className="group flex flex-col gap-3 rounded-2xl bg-neutral-900/90 border border-neutral-700/80 p-3.5 hover:border-orange-400/60 transition-colors"
            >
              <div className="relative aspect-video bg-neutral-900 rounded-xl overflow-hidden shadow-sm group-hover:shadow-xl transition-shadow">
                <Image
                  src={video.thumbnail}
                  alt={video.title}
                  fill
                  sizes="(max-width: 640px) 100vw, (max-width: 1024px) 50vw, 25vw"
                  className="object-cover transition-transform duration-500 group-hover:scale-105"
                />
                <div className="absolute inset-0 bg-black/15 group-hover:bg-black/35 transition-colors" />

                <div className="absolute inset-0 flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity duration-300 scale-90 group-hover:scale-100">
                  <PlayCircle className="w-14 h-14 text-white drop-shadow-lg" strokeWidth={1.5} />
                </div>

                <div className="absolute bottom-2.5 right-2.5 bg-black/85 backdrop-blur-sm text-white text-xs font-bold px-2 py-0.5 rounded-md">
                  {video.duration}
                </div>
              </div>

              <div className="flex flex-col px-1">
                <h3 className="text-base font-black text-white leading-snug line-clamp-2 group-hover:text-orange-400 transition-colors">
                  {video.title}
                </h3>
              </div>
            </motion.a>
          ))}
        </div>

        {/* BOTÓN MÓVIL -> LLEVA A LAS NOTAS GARNACHERAS */}
        <div className="mt-12 text-center md:hidden">
          <Link
            href={`/${locale}/notas`}
            className="inline-flex w-full justify-center items-center gap-2 px-6 py-4 bg-red-600 text-white font-bold rounded-xl hover:bg-red-700 transition-colors active:scale-95"
          >
            <Play className="w-5 h-5" />
            {t('button')}
          </Link>
        </div>

      </div>
    </section>
  );
};
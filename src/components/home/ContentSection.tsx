'use client';

import React, { useState, useEffect, useCallback } from 'react';
import { motion } from 'framer-motion';
import { Play } from 'lucide-react';
import { useTranslations } from 'next-intl';
import {
  isYouTubeVideoItem,
  type YouTubeSearchResponse
} from '@/types/youtube.types';
import Image from 'next/image';

interface YouTubeVideo {
  id: string;
  title: string;
  date: string;
  duration: string;
  views: string;
  likes: string;
  description: string;
  thumbnail: string;
  url: string;
}

const CHANNEL_ID = 'UCUAQgUTv4-OiAClB1jYTPnA';

const FALLBACK_VIDEOS: YouTubeVideo[] = [
  {
    id: 'T4mBE-nXVHg',
    title: 'Tamal CALLEJERO de $25 vs GOURMET de $350: ¿Vale la pena?',
    date: '2026-11-24',
    duration: '27:21',
    views: '319.7K',
    likes: '3.1K',
    description: 'La Ruta de la Garnacha',
    thumbnail: 'https://i.ytimg.com/vi/T4mBE-nXVHg/hqdefault.jpg',
    url: 'http://www.youtube.com/watch?v=T4mBE-nXVHg',
  },
  {
    id: '9igw5I1y9z4',
    title: 'Taco al PASTOR de $20 vs WAGYU de $195: ¿Vale la pena?',
    date: '2026-11-22',
    duration: '27:28',
    views: '236.1K',
    likes: '2.1K',
    description: 'La Ruta de la Garnacha',
    thumbnail: 'https://i.ytimg.com/vi/9igw5I1y9z4/hqdefault.jpg',
    url: 'http://www.youtube.com/watch?v=9igw5I1y9z4',
  },
  {
    id: 'kQAcWVSH2gg',
    title: 'La CHULADA de TACOS de BARRIO que me dejaron SIN PALABRAS | TODOS los del BARRIO los aman',
    date: '2023-04-18',
    duration: '09:25',
    views: '2.1M',
    likes: '28.7K',
    description: 'La Ruta de la Garnacha',
    thumbnail: 'https://i.ytimg.com/vi/kQAcWVSH2gg/hqdefault.jpg',
    url: 'http://www.youtube.com/watch?v=kQAcWVSH2gg',
  },
];

export const ContentSection: React.FC = () => {
  const t = useTranslations('ContentSection');
  const [videos, setVideos] = useState<YouTubeVideo[]>(FALLBACK_VIDEOS);
  const [isLoading, setIsLoading] = useState(false);

  const safeText = useCallback(
    (key: string, fallback: string) => {
      try {
        const value = t(key);

        return value && !value.includes('ContentSection.')
          ? value
          : fallback;
      } catch {
        return fallback;
      }
    },
    [t]
  );

  useEffect(() => {
    const apiKey = process.env.NEXT_PUBLIC_YOUTUBE_API_KEY;
    if (!apiKey) return;

    let cancelled = false;

    const fetchLatestVideos = async () => {
      setIsLoading(true);
      try {
        const response = await fetch(
          `https://www.googleapis.com/youtube/v3/search?key=${apiKey}&channelId=${CHANNEL_ID}&part=snippet,id&type=video&order=date&maxResults=4`
        );

        if (!response.ok) throw new Error('Fallo al conectar con YouTube API');

        const data: YouTubeSearchResponse = await response.json();

        if (!cancelled && Array.isArray(data.items) && data.items.length > 0) {
          const formattedVideos: YouTubeVideo[] = data.items
            .filter(isYouTubeVideoItem)
            .map((item) => {
              const videoId = item.id.videoId;
              return {
                id: videoId,
                title: item.snippet?.title ?? 'La Ruta de la Garnacha',
                date: item.snippet?.publishedAt
                  ? String(item.snippet.publishedAt).slice(0, 10)
                  : safeText('newBadge', 'Nuevo'),
                duration: safeText('watchBadge', 'Ver'),
                views: safeText('trendingBadge', 'Tendencia'),
                likes: '🔥',
                description: item.snippet?.description ?? '',
                thumbnail:
                  item.snippet?.thumbnails?.high?.url ||
                  `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`,
                url: `https://www.youtube.com/watch?v=${videoId}`,
              };
            });

          if (formattedVideos.length > 0) {
            setVideos(formattedVideos);
          }
        }
      } catch (error) {
        console.error('Usando videos de respaldo debido a un error:', error);
      } finally {
        if (!cancelled) {
          setIsLoading(false);
        }
      }
    };

    fetchLatestVideos();

    return () => {
      cancelled = true;
    };
  }, [safeText]);

  return (
    <section id="contenido" className="py-24 bg-zinc-950 text-white border-t border-zinc-900 relative">
      <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">

        {/* Cabecera Principal */}
        <div className="mb-10 flex flex-col sm:flex-row items-start sm:items-center justify-between gap-6">
          <div>
            <h2 className="text-3xl sm:text-4xl font-black text-white mb-2">
              {safeText('title', 'Últimos videos de La Ruta')}
            </h2>
            <p className="text-zinc-400 text-sm max-w-2xl">
              {safeText(
                'subtitle',
                'Acompáñanos a descubrir los sabores, mercados y esquinas más icónicas del país. Suscríbete para no perderte las nuevas rutas.'
              )}
            </p>
          </div>

          <a
            href="https://www.youtube.com/@larutadelagarnacha"
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-2 px-6 py-3 bg-[#CC0000] hover:bg-[#FF0000] text-white font-bold rounded-full transition-colors shadow-lg shadow-red-900/20 whitespace-nowrap"
          >
            <svg className="w-5 h-5 fill-current" viewBox="0 0 24 24" aria-hidden="true">
              <path d="M19.615 3.184c-3.604-.246-11.631-.245-15.23 0-3.897.266-4.356 2.62-4.385 8.816.029 6.185.484 8.549 4.385 8.816 3.6.245 11.626.246 15.23 0 3.897-.266 4.356-2.62 4.385-8.816-.029-6.185-.484-8.549-4.385-8.816zm-10.615 12.816v-8l8 3.993-8 4.007z" />
            </svg>
            {safeText('subscribe', 'Suscribirse')}{' '}
            <span className="ml-1 bg-white/20 px-2 py-0.5 rounded-full text-xs">2.4 M</span>
          </a>
        </div>

        {/* Grid de Videos */}
        <div
          className={`grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-6 relative transition-opacity duration-500 ${
            isLoading ? 'opacity-50' : 'opacity-100'
          }`}
        >
          {videos.map((video, index) => (
            <motion.a
              key={video.id}
              href={video.url}
              target="_blank"
              rel="noopener noreferrer"
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ delay: index * 0.1 }}
              className="group flex flex-col rounded-2xl bg-zinc-900/60 border border-zinc-800/80 p-3 hover:border-zinc-700 transition-colors"
            >
              <div className="relative aspect-video rounded-xl overflow-hidden mb-4 bg-zinc-900 border border-zinc-800 group-hover:border-zinc-600 transition-colors">
                <Image
                  src={video.thumbnail}
                  alt={video.title}
                  fill
                  sizes="(max-width: 640px) 100vw, (max-width: 1024px) 50vw, 25vw"
                  className="object-cover group-hover:scale-105 transition-transform duration-500"
                />

                <div className="absolute inset-0 bg-black/20 group-hover:bg-black/40 transition-colors flex items-center justify-center">
                  <div className="w-12 h-8 bg-[#CC0000] rounded-xl flex items-center justify-center opacity-0 group-hover:opacity-100 transform scale-90 group-hover:scale-100 transition-all duration-300">
                    <Play className="w-4 h-4 text-white fill-current" />
                  </div>
                </div>

                <div className="absolute bottom-2 right-2 bg-black/90 text-white text-[10px] font-bold px-1.5 py-0.5 rounded">
                  {video.duration}
                </div>
              </div>

              <div className="flex flex-col flex-1 px-1 pb-1">
                <h3
                  className="text-white font-bold text-sm leading-snug mb-1 line-clamp-2 group-hover:text-orange-400 transition-colors"
                  title={video.title}
                >
                  {video.title}
                </h3>
                <p className="text-zinc-500 text-[11px] mb-2">{video.date}</p>

                <div className="flex items-center gap-2 text-[11px] font-semibold text-zinc-500 mt-auto pt-2">
                  <span>{video.views}</span>
                  <span>•</span>
                  <span>{video.likes}</span>
                </div>
              </div>
            </motion.a>
          ))}
        </div>

      </div>
    </section>
  );
};
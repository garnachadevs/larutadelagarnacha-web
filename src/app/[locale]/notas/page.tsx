'use client';
import Image from 'next/image';
import React, { useState } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import { 
  Newspaper, Utensils, Calendar, ArrowRight, Clock, Search 
} from 'lucide-react';
import { useTranslations } from 'next-intl';

type FilterKey = 'all' | 'news' | 'recipes' | 'events';

export default function NotasPage() {
  const t = useTranslations('NotasPage');

  const [activeFilter, setActiveFilter] = useState<FilterKey>('all');
  const [searchQuery, setSearchQuery] = useState('');

  const FILTERS: { key: FilterKey; label: string }[] = [
    { key: 'all', label: t('filters.all') },
    { key: 'news', label: t('filters.news') },
    { key: 'recipes', label: t('filters.recipes') },
    { key: 'events', label: t('filters.events') },
  ];

  const ALL_NOTES = [
    {
      id: 1,
      categoryKey: 'news' as const,
      category: t('articles.n1.category'),
      icon: <Newspaper className="w-4 h-4" />,
      title: t('articles.n1.title'),
      excerpt: t('articles.n1.excerpt'),
      image: 'https://images.unsplash.com/photo-1551504734-5ee1c4a1479b?auto=format&fit=crop&w=1200&q=80',
      date: t('articles.n1.date'),
      readTime: t('articles.n1.readTime'),
      featured: true,
    },
    {
      id: 2,
      categoryKey: 'recipes' as const,
      category: t('articles.n2.category'),
      icon: <Utensils className="w-3.5 h-3.5" />,
      title: t('articles.n2.title'),
      excerpt: t('articles.n2.excerpt'),
      image: 'https://images.unsplash.com/photo-1584916201218-f4242ceb4809?auto=format&fit=crop&w=600&q=80',
      date: t('articles.n2.date'),
      readTime: t('articles.n2.readTime'),
      featured: false,
    },
    {
      id: 3,
      categoryKey: 'events' as const,
      category: t('articles.n3.category'),
      icon: <Calendar className="w-3.5 h-3.5" />,
      title: t('articles.n3.title'),
      excerpt: t('articles.n3.excerpt'),
      image: 'https://images.unsplash.com/photo-1565299624946-b28f40a0ae38?auto=format&fit=crop&w=600&q=80',
      date: t('articles.n3.date'),
      readTime: t('articles.n3.readTime'),
      featured: false,
    },
    {
      id: 4,
      categoryKey: 'news' as const,
      category: t('articles.n4.category'),
      icon: <Newspaper className="w-3.5 h-3.5" />,
      title: t('articles.n4.title'),
      excerpt: t('articles.n4.excerpt'),
      image: 'https://images.unsplash.com/photo-1504674900247-0877df9cc836?auto=format&fit=crop&w=600&q=80',
      date: t('articles.n4.date'),
      readTime: t('articles.n4.readTime'),
      featured: false,
    },
    {
      id: 5,
      categoryKey: 'recipes' as const,
      category: t('articles.n5.category'),
      icon: <Utensils className="w-3.5 h-3.5" />,
      title: t('articles.n5.title'),
      excerpt: t('articles.n5.excerpt'),
      image: 'https://images.unsplash.com/photo-1615870216519-2f9fa575fa5c?auto=format&fit=crop&w=600&q=80',
      date: t('articles.n5.date'),
      readTime: t('articles.n5.readTime'),
      featured: false,
    }
  ];

  const normalizedQuery = searchQuery.trim().toLowerCase();

  const filteredNotes = ALL_NOTES.filter((note) => {
    const matchesCategory = activeFilter === 'all' ? true : note.categoryKey === activeFilter;
    const matchesQuery =
      !normalizedQuery ||
      note.title.toLowerCase().includes(normalizedQuery) ||
      note.excerpt.toLowerCase().includes(normalizedQuery);
    return matchesCategory && matchesQuery;
  });

  const featuredNote =
    activeFilter === 'all' && !normalizedQuery
      ? filteredNotes.find((n) => n.featured)
      : null;

  const gridNotes = featuredNote
    ? filteredNotes.filter((n) => n.id !== featuredNote.id)
    : filteredNotes;

  return (
    <main className="min-h-screen bg-white font-sans selection:bg-orange-500/30 selection:text-orange-900">

      {/* 1. HERO SECTION */}
      <section className="pt-32 pb-12 px-4 sm:px-6 lg:px-8 max-w-7xl mx-auto border-b border-zinc-200">
        <div className="flex flex-col md:flex-row md:items-end justify-between gap-8">
          <div className="max-w-3xl">
            <motion.h1 
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              className="text-4xl md:text-6xl font-black text-zinc-900 tracking-tight leading-tight mb-4"
            >
              {t('titlePrefix')}<span className="text-orange-500">{t('titleHighlight')}</span>
            </motion.h1>
            <motion.p 
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ delay: 0.1 }}
              className="text-lg text-zinc-600 leading-relaxed"
            >
              {t('subtitle')}
            </motion.p>
          </div>

          {/* Buscador */}
          <motion.div 
            initial={{ opacity: 0, x: 20 }}
            animate={{ opacity: 1, x: 0 }}
            transition={{ delay: 0.2 }}
            className="w-full md:w-72 relative"
          >
            <input 
              type="text" 
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder={t('searchPlaceholder')}
              className="w-full pl-11 pr-4 py-3 bg-zinc-50 border border-zinc-200 rounded-xl text-sm focus:outline-none focus:border-orange-500 focus:ring-1 focus:ring-orange-500 transition-all text-zinc-900"
            />
            <Search className="w-5 h-5 text-zinc-400 absolute left-4 top-3.5" />
          </motion.div>
        </div>
      </section>

      {/* 2. FILTROS (SIN STICKY PARA QUE NO SE QUEDE ATORADO AL BAJAR) */}
      <section className="py-6 bg-white border-b border-zinc-200">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 flex gap-3 overflow-x-auto pb-1 scrollbar-hide">
          {FILTERS.map((filter) => (
            <button
              key={filter.key}
              onClick={() => setActiveFilter(filter.key)}
              className={`px-5 py-2 rounded-full text-sm font-bold whitespace-nowrap transition-colors ${
                activeFilter === filter.key 
                  ? 'bg-zinc-900 text-white' 
                  : 'bg-zinc-100 text-zinc-600 hover:bg-zinc-200 hover:text-zinc-900 border border-zinc-200'
              }`}
            >
              {filter.label}
            </button>
          ))}
        </div>
      </section>

      {/* 3. CONTENIDO (NOTAS) */}
      <section className="py-12 bg-zinc-50 min-h-screen">
        <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8">
          
          <AnimatePresence mode="wait">
            <motion.div
              key={`${activeFilter}-${normalizedQuery}`}
              initial={{ opacity: 0, y: 20 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: -20 }}
              transition={{ duration: 0.3 }}
            >
              
              {/* NOTA DESTACADA */}
              {featuredNote && (
                <article className="mb-12 group bg-white border border-zinc-200 rounded-3xl overflow-hidden shadow-sm hover:shadow-xl transition-all duration-300 flex flex-col md:flex-row cursor-pointer">
                  <div className="w-full md:w-3/5 h-64 md:h-[400px] overflow-hidden relative">
                    <Image
                      src={featuredNote.image}
                      alt={featuredNote.title}
                      fill
                      sizes="(max-width: 768px) 100vw, 60vw"
                      className="object-cover group-hover:scale-105 transition-transform duration-700"
                    />
                  </div>
                  <div className="w-full md:w-2/5 p-8 md:p-12 flex flex-col justify-center">
                    <div className="flex items-center gap-3 mb-6">
                      <span className="inline-flex items-center gap-1.5 px-3 py-1 bg-orange-100 text-orange-600 text-[10px] font-black uppercase tracking-wider rounded-lg">
                        {featuredNote.icon}
                        {featuredNote.category}
                      </span>
                      <span className="flex items-center gap-1 text-xs font-bold text-zinc-400">
                        <Clock className="w-3.5 h-3.5" /> {featuredNote.readTime}
                      </span>
                    </div>
                    <h2 className="text-2xl md:text-3xl font-black text-zinc-900 leading-tight mb-4 group-hover:text-orange-500 transition-colors">
                      {featuredNote.title}
                    </h2>
                    <p className="text-zinc-600 leading-relaxed mb-8">
                      {featuredNote.excerpt}
                    </p>
                    <div className="mt-auto flex items-center justify-between">
                      <span className="text-xs font-bold text-zinc-400">{featuredNote.date}</span>
                      <div className="flex items-center text-orange-500 font-bold text-sm gap-2">
                        {t('readMore')} <ArrowRight className="w-4 h-4 group-hover:translate-x-1 transition-transform" />
                      </div>
                    </div>
                  </div>
                </article>
              )}

              {/* GRID DEL RESTO DE LAS NOTAS */}
              <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-8">
                {gridNotes.map((note) => (
                  <article
                    key={note.id}
                    className="group bg-white border border-zinc-200 rounded-3xl overflow-hidden shadow-sm hover:shadow-xl hover:border-orange-300 transition-all duration-300 flex flex-col cursor-pointer"
                  >
                    <div className="h-56 relative overflow-hidden bg-zinc-100">
                      <Image
                        src={note.image}
                        alt={note.title}
                        fill
                        sizes="(max-width: 768px) 100vw, (max-width: 1024px) 50vw, 33vw"
                        className="object-cover group-hover:scale-105 transition-transform duration-500"
                      />

                      <div className="absolute top-4 left-4">
                        <span className="inline-flex items-center gap-1.5 px-3 py-1.5 bg-white/90 backdrop-blur-sm border border-white/20 text-zinc-900 text-[10px] font-black uppercase tracking-wider rounded-lg shadow-sm">
                          {note.icon}
                          {note.category}
                        </span>
                      </div>
                    </div>

                    <div className="p-6 flex flex-col flex-1">
                      <div className="flex justify-between items-center mb-3">
                        <span className="text-[10px] font-bold text-zinc-400">{note.date}</span>
                        <span className="flex items-center gap-1 text-[10px] font-bold text-zinc-400">
                          <Clock className="w-3 h-3" /> {note.readTime}
                        </span>
                      </div>
                      
                      <h3 className="text-lg font-black text-zinc-900 leading-tight mb-3 group-hover:text-orange-500 transition-colors">
                        {note.title}
                      </h3>
                      
                      <p className="text-sm text-zinc-600 line-clamp-3 mb-6 flex-1">
                        {note.excerpt}
                      </p>
                      
                      <div className="mt-auto flex items-center text-orange-500 font-bold text-xs gap-1.5 group-hover:gap-2 transition-all">
                        {t('continueReading')} <ArrowRight className="w-3.5 h-3.5" />
                      </div>
                    </div>
                  </article>
                ))}
              </div>

              {/* MENSAJE VACÍO */}
              {gridNotes.length === 0 && !featuredNote && (
                <div className="text-center py-24">
                  <div className="w-16 h-16 bg-zinc-100 text-zinc-400 rounded-full flex items-center justify-center mx-auto mb-4">
                    <Newspaper className="w-8 h-8" />
                  </div>
                  <h3 className="text-xl font-black text-zinc-900 mb-2">{t('emptyTitle')}</h3>
                  <p className="text-zinc-500">{t('emptySubtitle')}</p>
                </div>
              )}

            </motion.div>
          </AnimatePresence>
          
        </div>
      </section>

    </main>
  );
}
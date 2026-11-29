'use client';

import React, { useState, useEffect } from 'react';
import { motion } from 'framer-motion';
import { ChevronLeft, ChevronRight, CalendarCheck, ShoppingBag, PlayCircle } from 'lucide-react';
import Link from 'next/link';
// 1. Importamos el hook de traducciones
import { useTranslations, useLocale } from 'next-intl';

export const HeroBanner: React.FC = () => {
  const [currentIndex, setCurrentIndex] = useState(0);
  
  // 2. Inicializamos el traductor apuntando a la sección "Hero" de nuestro JSON
  const t = useTranslations('Hero');
  const locale = useLocale();

  // 3. Reconstruimos los datos del carrusel jalando los textos traducidos (con 't')
  const UNIVERSO_DATA = [
    {
      id: 1,
      tag: t('card1.tag'),
      title: t('card1.title'),
      subtitle: t('card1.subtitle'),
      description: t('card1.description'),
      image: "/img/3.jpg", 
      buttonText: t('card1.button'),
      buttonLink: `/${locale}/tours`,
      Icon: CalendarCheck
    },
    {
      id: 2,
      tag: t('card2.tag'),
      title: t('card2.title'),
      subtitle: t('card2.subtitle'),
      description: t('card2.description'),
      image: "/img/2.jpg", 
      buttonText: t('card2.button'),
      buttonLink: `/${locale}/tienda`,
      Icon: ShoppingBag
    },
    {
      id: 3,
      tag: t('card3.tag'),
      title: t('card3.title'),
      subtitle: t('card3.subtitle'),
      description: t('card3.description'),
      image: "/img/6.jpg", 
      buttonText: t('card3.button'),
      buttonLink: `/${locale}/notas`, 
      Icon: PlayCircle
    }
  ];

  const nextSlide = () => {
    setCurrentIndex((prevIndex) => (prevIndex === UNIVERSO_DATA.length - 1 ? 0 : prevIndex + 1));
  };

  const prevSlide = () => {
    setCurrentIndex((prevIndex) => (prevIndex === 0 ? UNIVERSO_DATA.length - 1 : prevIndex - 1));
  };

  
  const slideCount = UNIVERSO_DATA.length;

  useEffect(() => {
    const timer = setTimeout(() => {
      setCurrentIndex((prevIndex) =>
        (prevIndex + 1) % slideCount
      );
    }, 5000);

    return () => clearTimeout(timer);
  }, [currentIndex, slideCount]);
  

  return (
    <section className="py-24 bg-neutral-50 relative overflow-hidden">
      <div className="max-w-6xl mx-auto px-4 sm:px-6 lg:px-8">
        
        <div className="text-center mb-12">
          {/* 4. Leemos el título global desde el JSON */}
          <h2 className="text-3xl md:text-4xl font-black text-neutral-900 uppercase tracking-tight">
            {t('tituloGlobal').split(' ').map((word, i, arr) => 
              i === arr.length - 1 ? <span key={i} className="text-orange-500"> {word}</span> : <span key={i}>{word} </span>
            )}
          </h2>
        </div>

        <div className="relative">
          <div className="bg-white rounded-[2rem] shadow-xl border border-neutral-100 overflow-hidden relative min-h-[420px]">
            <motion.div
              className="flex w-full h-full"
              animate={{ x: `-${currentIndex * 100}%` }}
              transition={{ type: "tween", ease: "easeInOut", duration: 0.6 }}
            >
              {UNIVERSO_DATA.map((item, index) => (
                <div key={item.id} className="w-full shrink-0 flex flex-col md:flex-row">
                  
                  <div className="w-full md:w-1/2 relative h-64 md:h-auto bg-neutral-900 overflow-hidden">
                    <motion.img 
                      src={item.image} 
                      alt={item.title}
                      animate={{ scale: currentIndex === index ? 1.05 : 1 }}
                      transition={{ duration: 6, ease: "linear" }}
                      className="absolute inset-0 w-full h-full object-cover opacity-95"
                    />
                    <div className="absolute inset-0 bg-gradient-to-t from-black/40 to-transparent md:hidden" />
                  </div>

                  <div className="w-full md:w-1/2 p-8 md:p-12 flex flex-col justify-center bg-white">
                    
                    <div className="inline-flex items-center gap-1.5 text-orange-500 font-bold text-sm uppercase tracking-wider mb-4">
                      {React.createElement(item.Icon, { className: "w-4 h-4" })}
                      {item.tag}
                    </div>
                    
                    <h3 className="text-3xl md:text-4xl font-black text-neutral-900 uppercase mb-2 leading-tight">
                      {item.title}
                    </h3>
                    
                    <h4 className="text-lg md:text-xl text-orange-500 font-medium mb-6">
                      {item.subtitle}
                    </h4>
                    
                    <p className="text-base text-neutral-600 leading-relaxed mb-10">
                      {item.description}
                    </p>
                    
                    <div className="mt-auto">
                      <Link 
                        href={item.buttonLink}
                        className="inline-flex items-center gap-2 px-8 py-4 bg-orange-500 text-white text-lg font-bold rounded-2xl hover:bg-orange-600 hover:shadow-lg hover:shadow-orange-500/30 transition-all active:scale-95"
                      >
                        {React.createElement(item.Icon, { className: "w-5 h-5" })}
                        {item.buttonText}
                      </Link>
                    </div>
                  </div>

                </div>
              ))}
            </motion.div>
          </div>

          <div className="absolute top-1/2 -translate-y-1/2 -left-4 md:-left-6 z-10">
            <button 
              onClick={prevSlide}
              className="w-12 h-12 flex items-center justify-center bg-white border border-neutral-200 text-neutral-600 rounded-full shadow-lg hover:bg-orange-50 hover:text-orange-500 hover:border-orange-200 transition-colors"
            >
              <ChevronLeft className="w-6 h-6 ml-[-2px]" />
            </button>
          </div>
          
          <div className="absolute top-1/2 -translate-y-1/2 -right-4 md:-right-6 z-10">
            <button 
              onClick={nextSlide}
              className="w-12 h-12 flex items-center justify-center bg-white border border-neutral-200 text-neutral-600 rounded-full shadow-lg hover:bg-orange-50 hover:text-orange-500 hover:border-orange-200 transition-colors"
            >
              <ChevronRight className="w-6 h-6 mr-[-2px]" />
            </button>
          </div>
        </div>

        <div className="flex justify-center gap-2 mt-8">
          {UNIVERSO_DATA.map((_, index) => (
            <button
              key={index}
              onClick={() => setCurrentIndex(index)}
              className={`h-2.5 rounded-full transition-all duration-300 ${
                currentIndex === index ? 'w-8 bg-orange-500' : 'w-2.5 bg-neutral-300 hover:bg-neutral-400'
              }`}
            />
          ))}
        </div>

      </div>
    </section>
  );
};
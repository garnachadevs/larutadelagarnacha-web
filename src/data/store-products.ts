
export interface StoreProduct {
  id: string;
  slug: string;
  title: string;
  price: number;
  image: string;
  gallery: string[];
  tag: string;
  description: string;
  descriptionEn: string;
}

export const SIZES = ['S', 'M', 'L', 'XL'];

export const PRODUCTS: StoreProduct[] = [
  {
    id: 'p-1',
    slug: 'playera-letras-trompo',
    title: 'Playera Oversize "Letras Trompo"',
    price: 420,
    image: '/img/1.jpg',
    gallery: [],
    tag: 'Más Vendida',
    description:
      'Diseño tipográfico clásico que forma la silueta de nuestro amado trompo al pastor. Puro orgullo garnachero.',
    descriptionEn:
      'A classic typographic design inspired by our beloved al pastor spit.',
  },
  {
    id: 'p-2',
    slug: 'playera-santo-patrono',
    title: 'Playera Oversize "Santo Patrono"',
    price: 420,
    image: '/img/2.jpg',
    gallery: [],
    tag: 'Nuevo Drop',
    description:
      'El santo patrono de los tacos iluminando tu camino. Perdóname nutriólogo, por esta vida gorda.',
    descriptionEn:
      'The patron saint of tacos lighting your way.',
  },
  {
    id: 'p-3',
    slug: 'playera-sello-perdoname',
    title: 'Playera Oversize "Sello Perdóname"',
    price: 420,
    image: '/img/3.jpg',
    gallery: [],
    tag: 'Clásico',
    description:
      'El sello oficial de la comunidad. Diseño circular tipo vintage para representar al barrio donde vayas.',
    descriptionEn:
      'The official community seal with a vintage circular design.',
  },
];

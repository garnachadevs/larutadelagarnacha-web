
BEGIN;

-- ==========================================
-- 1. PRODUCTOS DE DEMOSTRACION
-- ==========================================

INSERT INTO public.productos (
    slug,
    nombre_es,
    nombre_en,
    descripcion_es,
    descripcion_en,
    categoria,
    etiqueta_es,
    etiqueta_en,
    estado
)
VALUES
(
    'playera-letras-trompo',
    'Playera Oversize "Letras Trompo"',
    'Oversized "Letras Trompo" T-shirt',
    'Diseño tipográfico clásico que forma la silueta de nuestro amado trompo al pastor. Puro orgullo garnachero.',
    'A classic typographic design inspired by our beloved al pastor spit.',
    'merch',
    'Más Vendida',
    'Best Seller',
    'publicado'
),
(
    'playera-santo-patrono',
    'Playera Oversize "Santo Patrono"',
    'Oversized "Santo Patrono" T-shirt',
    'El santo patrono de los tacos iluminando tu camino. Perdóname nutriólogo, por esta vida gorda.',
    'The patron saint of tacos lighting your way.',
    'merch',
    'Nuevo Drop',
    'New Drop',
    'publicado'
),
(
    'playera-sello-perdoname',
    'Playera Oversize "Sello Perdóname"',
    'Oversized "Sello Perdóname" T-shirt',
    'El sello oficial de la comunidad. Diseño circular tipo vintage para representar al barrio donde vayas.',
    'The official community seal with a vintage circular design.',
    'merch',
    'Clásico',
    'Classic',
    'publicado'
)
ON CONFLICT (slug) DO NOTHING;


-- ==========================================
-- 2. VARIANTES POR TALLA
-- ==========================================

INSERT INTO public.variantes_producto (
    producto_id,
    sku,
    talla,
    color,
    precio_centavos,
    activo
)
SELECT
    p.id,
    codigos.prefijo || '-NEG-' || tallas.talla,
    tallas.talla,
    'negro',
    42000,
    true

FROM public.productos AS p

JOIN (
    VALUES
        ('playera-letras-trompo', 'LTR'),
        ('playera-santo-patrono', 'STP'),
        ('playera-sello-perdoname', 'SLP')
) AS codigos(slug, prefijo)
ON p.slug = codigos.slug

CROSS JOIN (
    VALUES
        ('S'),
        ('M'),
        ('L'),
        ('XL')
) AS tallas(talla)

ON CONFLICT DO NOTHING;


-- ==========================================
-- 3. FOTOGRAFIAS DE PRODUCTOS
-- ==========================================

INSERT INTO public.imagenes_producto (
    producto_id,
    ruta,
    alt_es,
    alt_en,
    orden
)
SELECT
    id,
    slug || '/principal.jpg',
    nombre_es,
    nombre_en,
    0

FROM public.productos

WHERE slug IN (
    'playera-letras-trompo',
    'playera-santo-patrono',
    'playera-sello-perdoname'
)

ON CONFLICT (producto_id, ruta) DO NOTHING;

COMMIT;

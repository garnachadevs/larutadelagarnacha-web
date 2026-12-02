-- SOLO DESARROLLO: fechas y capacidad inventadas EXCLUSIVAMENTE para pruebas.
-- NO usar en produccion. IDs estables: volver a ejecutar no duplica ni cambia sesiones.
BEGIN;

-- Fallar de forma explicita si el catalogo no se ha insertado.
DO $$
BEGIN
    IF (
        SELECT COUNT(*) FROM public.tours
        WHERE slug IN ('centro-historico', 'merced-jamaica', 'tepito',
                       'coyoacan', 'narvarte', 'ultimate-taco')
          AND estado = 'publicado'
    ) <> 6 THEN
        RAISE EXCEPTION 'Primero inserta y publica los seis tours de demostracion';
    END IF;
END;
$$;

WITH datos(id, slug, dias, horas, hora_inicio) AS (
    VALUES
    ('31834dfc-bfe0-59e3-8b30-c8ed8415942d'::uuid, 'centro-historico', 7, 4, 10),
    ('2981b407-1e54-5535-9cf7-cc82f32522fb'::uuid, 'centro-historico', 14, 4, 10),
    ('f1184d8d-ebe5-5364-a004-d1091177bd52'::uuid, 'merced-jamaica', 8, 4, 10),
    ('74d9427b-e76f-5a49-9368-dd32c591b8e7'::uuid, 'tepito', 9, 4, 10),
    ('0d5cfd00-779b-5e0e-b90e-7809b3bc145e'::uuid, 'coyoacan', 10, 4, 10),
    ('205a9e5b-f9db-55f1-a068-5b2e6e01ecbb'::uuid, 'narvarte', 11, 4, 10),
    ('d1d8d5c8-1d21-50c9-bf6e-d072e62b0516'::uuid, 'ultimate-taco', 12, 5, 15)
), fechas AS (
    SELECT d.*, t.id AS tour_id,
           (((now() AT TIME ZONE 'America/Mexico_City')::date + d.dias)
             + make_time(d.hora_inicio, 0, 0)) AT TIME ZONE 'America/Mexico_City' AS inicio
    FROM datos d
    JOIN public.tours t ON t.slug = d.slug AND t.estado = 'publicado'
)
INSERT INTO public.sesiones_tour (
    id, tour_id, fecha_inicio, fecha_fin, ventas_desde, ventas_hasta,
    precio_centavos, capacidad, entrega_merch_habilitada, estado
)
SELECT id, tour_id, inicio, inicio + make_interval(hours => horas),
       now(), inicio - interval '1 hour', 155000, 7, false, 'programada'
FROM fechas
ON CONFLICT (id) DO NOTHING;
-- Comprobar que existen las siete sesiones y corresponden a los tours correctos.
DO $$
BEGIN
    IF (
        SELECT COUNT(*)
        FROM (VALUES
        ('31834dfc-bfe0-59e3-8b30-c8ed8415942d'::uuid, 'centro-historico'),
        ('2981b407-1e54-5535-9cf7-cc82f32522fb'::uuid, 'centro-historico'),
        ('f1184d8d-ebe5-5364-a004-d1091177bd52'::uuid, 'merced-jamaica'),
        ('74d9427b-e76f-5a49-9368-dd32c591b8e7'::uuid, 'tepito'),
        ('0d5cfd00-779b-5e0e-b90e-7809b3bc145e'::uuid, 'coyoacan'),
        ('205a9e5b-f9db-55f1-a068-5b2e6e01ecbb'::uuid, 'narvarte'),
        ('d1d8d5c8-1d21-50c9-bf6e-d072e62b0516'::uuid, 'ultimate-taco')
        ) AS d(id, slug)
        JOIN public.sesiones_tour s ON s.id = d.id
        JOIN public.tours t ON t.id = s.tour_id AND t.slug = d.slug
    ) <> 7 THEN
        RAISE EXCEPTION 'No se encontraron las siete sesiones esperadas';
    END IF;
END;
$$;

COMMIT;

SELECT t.nombre_es AS tour,
       s.fecha_inicio AT TIME ZONE 'America/Mexico_City' AS inicio_local,
       s.precio_centavos, s.capacidad, s.disponibles, s.estado
FROM public.sesiones_tour s
JOIN public.tours t ON t.id = s.tour_id
WHERE s.id IN (
    '31834dfc-bfe0-59e3-8b30-c8ed8415942d'::uuid,
    '2981b407-1e54-5535-9cf7-cc82f32522fb'::uuid,
    'f1184d8d-ebe5-5364-a004-d1091177bd52'::uuid,
    '74d9427b-e76f-5a49-9368-dd32c591b8e7'::uuid,
    '0d5cfd00-779b-5e0e-b90e-7809b3bc145e'::uuid,
    '205a9e5b-f9db-55f1-a068-5b2e6e01ecbb'::uuid,
    'd1d8d5c8-1d21-50c9-bf6e-d072e62b0516'::uuid
)
ORDER BY s.fecha_inicio;



BEGIN;

-- ==========================================
-- 1. ACTIVAR ROW LEVEL SECURITY
-- ==========================================

ALTER TABLE public.perfiles
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tickets
ENABLE ROW LEVEL SECURITY;


-- ==========================================
-- 2. REVOCAR PERMISOS EXCESIVOS
-- ==========================================

REVOKE ALL PRIVILEGES
ON TABLE public.perfiles
FROM PUBLIC, anon, authenticated;

REVOKE ALL PRIVILEGES
ON TABLE public.tickets
FROM PUBLIC, anon, authenticated;


-- ==========================================
-- 3. ELIMINAR POLÍTICAS INSEGURAS
-- ==========================================

DROP POLICY IF EXISTS
"Los perfiles son públicos para ver."
ON public.perfiles;

DROP POLICY IF EXISTS
"Los usuarios pueden actualizar su propio perfil."
ON public.perfiles;


-- ==========================================
-- 4. PERMISOS LIMITADOS PARA CLIENTES
-- ==========================================

GRANT SELECT
ON TABLE public.perfiles
TO authenticated;

GRANT UPDATE (
    nombre,
    apellido,
    telefono,
    avatar_url,
    avatar_config
)
ON TABLE public.perfiles
TO authenticated;


-- ==========================================
-- 5. POLÍTICA DE LECTURA DEL PERFIL
-- ==========================================

CREATE POLICY "perfiles_select_propio"
ON public.perfiles
FOR SELECT
TO authenticated
USING (
    (SELECT auth.uid()) = id
);


-- ==========================================
-- 6. POLÍTICA DE ACTUALIZACIÓN DEL PERFIL
-- ==========================================

CREATE POLICY "perfiles_update_propio"
ON public.perfiles
FOR UPDATE
TO authenticated
USING (
    (SELECT auth.uid()) = id
)
WITH CHECK (
    (SELECT auth.uid()) = id
);


-- ==========================================
-- 7. PROTEGER EL ROL DEL USUARIO
-- ==========================================

ALTER TABLE public.perfiles
ALTER COLUMN rol SET DEFAULT 'cliente';

ALTER TABLE public.perfiles
ALTER COLUMN rol SET NOT NULL;


-- ==========================================
-- 8. EVITAR DUPLICADOS DE WORDPRESS
-- ==========================================

CREATE UNIQUE INDEX IF NOT EXISTS
perfiles_wp_usuario_id_unique
ON public.perfiles (wp_usuario_id)
WHERE wp_usuario_id IS NOT NULL;


-- ==========================================
-- 9. CORREGIR VALORES DE FECHA PREDETERMINADOS
-- ==========================================

ALTER TABLE public.perfiles
ALTER COLUMN fecha_creacion SET DEFAULT now();

ALTER TABLE public.tickets
ALTER COLUMN created_at SET DEFAULT now();


COMMIT;

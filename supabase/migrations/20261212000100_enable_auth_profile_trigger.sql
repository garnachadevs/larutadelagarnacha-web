BEGIN;

-- Activar la creacion automatica de perfiles
-- al registrar usuarios mediante Supabase Auth.

CREATE TRIGGER lrg_on_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.manejar_nuevo_usuario();

COMMIT;

# Recuperación controlada del MFA administrativo

## Alcance

El panel exige una cuenta administrativa activa, JWT AAL2, sesión vigente y factor
TOTP verificado y expresamente aprobado. El registro de un factor no equivale a
su aprobación. La pantalla de Seguridad permite el registro y la verificación,
pero no concede permisos administrativos ni permite eliminar un factor verificado.

El ensayo de este documento es **local exclusivamente**. No instala una puerta de
emergencia, no modifica la política MFA, no añade claves de recuperación y no
cambia la cuenta administrativa principal. No sustituye una auditoría de producción.

## Procedimiento del operador ante pérdida, robo o cambio de dispositivo

1. Confirmar la identidad del titular por un canal independiente de la cuenta afectada.
   Registrar quién solicita y autoriza el cambio, motivo, fecha y cuenta exacta.
   No aprobar un reemplazo solo porque alguien conoce la contraseña o envía un QR.
2. Identificar el UUID exacto del usuario y sus factores sin consultar ni exportar
   secretos TOTP. Revocar las aprobaciones activas afectadas en
   `public.administradores_factores_mfa` (establecer `fecha_revocacion`).
   Conservar esos registros para auditoría; verificar que la autorización
   administrativa ya no funciona. Ante sospecha de compromiso de identidad,
   desactivar también la membresía hasta resolverlo.
3. El operador autorizado usa la API administrativa de Auth, exclusivamente desde
   un entorno privado, para retirar el factor perdido:
   `auth.admin.mfa.deleteFactor({ userId, id })`. No escribir ni borrar
   directamente filas de `auth.mfa_factors`. No compartir la clave privada.
4. Si existe riesgo de compromiso, rotar la contraseña por el procedimiento de
   recuperación de identidad apropiado. Eliminar las sesiones antiguas con
   logout global. La API `auth.admin.signOut(jwt, 'global')` requiere un JWT
   válido de esa cuenta; si no se dispone de uno, realizar el cierre global
   desde una nueva sesión legítima recuperada. No reutilizar un token ajeno.
   Comprobar que no queda ninguna sesión anterior y que no puede renovarse.
   No asumir que los JWT antiguos desaparecen del navegador instantáneamente:
   las funciones administrativas comprueban la sesión y la aprobación
   también en PostgreSQL.
5. El titular entra de nuevo, configura Google Authenticator en el dispositivo
   recuperado y verifica el TOTP. Si la membresía fue desactivada, solo el
   operador puede reactivarla, después de confirmar la identidad; no se
   restaura una aprobación antigua. La cuenta sigue sin permisos hasta que
   el operador apruebe el factor nuevo.
6. Confirmar por un canal independiente la identidad del titular y el
   identificador exacto del factor nuevo (nunca el QR, código de seis dígitos
   ni la semilla TOTP). Comprobar que ese factor pertenece a la cuenta,
   está verificado, tiene una sesión AAL2 vigente asociada y no queda una
   aprobación antigua activa. Insertar una nueva aprobación con ese UUID,
   sin reutilizar ni borrar la aprobación revocada.
7. Confirmar desde una sesión AAL2 nueva que el acceso funciona y que sesiones
   antiguas, contraseña sola y otros factores no autorizan operaciones.
   Registrar el resultado; si alguna comprobación falla, mantener el
   factor sin aprobar o revocarlo. No volver a una política sin MFA.

Los pasos de operador requieren permisos de infraestructura independientes
del panel. No se ofrece una función de recuperación pública ni una aprobación
automática. Este procedimiento todavía debe verificarse para el despliegue
remoto antes de habilitar el panel en producción.

## Ensayo local automatizado

Desde el repositorio web, con Supabase local en marcha y la migración
`20261217000400` aplicada:

```sh
node scripts/qa-admin-mfa-recovery.mjs
node scripts/qa-admin-mfa-recovery.mjs --run
```

La primera invocación inspecciona el laboratorio. La segunda crea una cuenta
aleatoria de prueba, genera credenciales solo en memoria y usa las API reales
de Auth y PostgREST. Comprueba la aprobación inicial, revocación inmediata,
eliminación del factor, rotación de contraseña, cierre global de sesiones,
rechazo de renovación antigua, registro del reemplazo y aprobación explícita.
Las pruebas de escritura usan argumentos inválidos para llegar a la validación
sin modificar ningún pedido. El script elimina la membresía, aprobaciones e
identidad de prueba al finalizar, incluso si ocurre un error manejable.

El ensayo no toca cuentas existentes. Si la máquina se apaga o el proceso es
terminado abruptamente, puede quedar una cuenta de prueba. El correo aleatorio
se imprime antes de crearla; comprobar exclusivamente esa identidad, revocar
sus aprobaciones, desactivar su membresía, quitar sus filas administrativas y
eliminarla mediante Auth Admin. No eliminar cuentas por prefijo en bloque.
Los eventos de auditoría internos de Auth pueden permanecer como historial.

## Referencias oficiales

- https://supabase.com/docs/reference/javascript/auth-admin-deletefactor
- https://supabase.com/docs/reference/javascript/auth-admin-updateuserbyid
- https://supabase.com/docs/reference/javascript/auth-admin-signout
- https://supabase.com/docs/guides/auth/sessions

## Regresión de módulos administrativos con MFA

Después del ensayo de recuperación se puede ejecutar:

```sh
node scripts/qa-admin-mfa-recovery.mjs --regression
```

Esta modalidad registra una nueva cuenta de QA con un factor real, lo verifica,
lo aprueba y pasa exclusivamente su UUID a 16 pruebas SQL existentes adaptadas
a MFA. No selecciona al administrador principal ni reactiva al administrador
anterior. Las pruebas siguen usando transacciones con rollback y comprobaciones
de permisos y datos originales. El identificador de sesión se obtiene de la
sesión AAL2 aprobada por PostgreSQL, sin leer sus secretos ni emitir JWT.
Las claims se simulan únicamente dentro de las conexiones de prueba como
postgres; la comprobación real por PostgREST se realiza antes y después.

Detener la suite ante el primer error. No sustituir por éxito una prueba que no
se ejecuta. La cuenta temporal se elimina mediante la misma limpieza del ensayo
de recuperación. Las pruebas de imágenes, retirada y cargas físicas de Storage
se ejecutan por separado mediante la modalidad documentada abajo. La prueba
histórica de preparación de política MFA corresponde al estado anterior a la
aprobación y no debe volver a ejecutarse sobre la base actualmente configurada.

## Regresión de Storage con MFA

```sh
node scripts/qa-admin-mfa-recovery.mjs --storage-regression
```

El runner crea una sola identidad temporal MFA y ejecuta las tres pruebas de
Storage versionadas bajo `scripts/qa-storage-*.mjs`. Cada una verifica el
destino local, el bucket, el hash de su SQL y la sesión aprobada de esa
identidad. Las tres conservan las fases SQL/Storage de los runners originales:

- Galería: nueve objetos WebP reales y operaciones de orden y registro.
- Retirada: eliminación física de una imagen de QA, con conservación de otra.
- Cargas: intenciones, descarte, recuperación y llegada tardía de archivos.

Se generan nombres aislados, se hacen rollback de los datos SQL y se eliminan
los archivos ficticios usando exclusivamente la API Storage. La huella de
objetos de productos se compara antes y después. La cuenta temporal se
elimina al terminar. Si el proceso se interrumpe abruptamente, se imprime el
UUID de la carpeta de QA para localizarla; no eliminar objetos ajenos ni
carpetas en bloque. Evitar otras modificaciones de catálogo o Storage durante
la ejecución. No ejecutar los tres scripts subordinados directamente.

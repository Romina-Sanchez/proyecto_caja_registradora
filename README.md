# Caja Registradora Inteligente

Aplicación Flutter de caja para minimarket. Firebase Authentication administra las cuentas y Cloud Firestore comparte catálogo, stock, ventas, movimientos y conflictos. SQLite conserva una copia local y la cola de ventas pendientes. Los cobros con efectivo, tarjeta y QR son simulados.

## Arquitectura Firebase Spark

- **Firestore:** base de datos compartida. La app Flutter lee y escribe directamente con el SDK cliente; las transacciones procesan ventas conectadas y actualizan el stock sin permitir que quede negativo.
- **SQLite:** catálogo para trabajar sin conexión, ventas locales y cola persistente. Las ventas offline aparecen en las otras cajas al reconectarse; si varias cajas vendieron la misma última unidad, se guardan todas las ventas y se genera un conflicto.
- **Firebase Authentication:** identifica a cada cajero. El administrador se registra en la colección `admins` y puede mantener el catálogo y el inventario.
- **Firebase AI Logic:** envía las fotos a Gemini Developer API desde la app; no requiere Cloud Functions y puede usarse en Spark con las cuotas gratuitas disponibles.
- El servidor Express/SQLite anterior queda como herramienta de migración, no se requiere para operar.

## Configurar el proyecto Firebase

El proyecto configurado es `caja-registradora-d87d8` y Android ya está enlazado. En Firebase Console, habilita Authentication (correo/contraseña) y crea Firestore en modo producción.

Desde PowerShell, dentro de esta carpeta:

```powershell
firebase login
firebase deploy --only firestore:rules --project=caja-registradora-d87d8
```

Registra el primer usuario en Authentication y copia su UID. En Firestore crea manualmente el documento:

- Colección: `admins`
- ID del documento: el UID del usuario administrador
- Campo: `role` (string) = `admin`

Este paso inicial se hace desde Firebase Console; las reglas impiden que un usuario se otorgue a sí mismo permisos de administrador. Los demás usuarios pueden iniciar sesión y vender, pero no cambiar catálogo ni inventario.

No hace falta habilitar facturación para Firestore mientras el uso permanezca dentro de las cuotas Spark. No despliegues `functions` para probar ventas ni Gemini. En Firebase Console abre **AI Services → AI Logic → Get started**, selecciona **Gemini Developer API** y completa la configuración recomendada. La app de depuración activa App Check Debug: al ejecutarla, registra el token que aparece en los logs en **App Check → Apps → Manage debug tokens**. No publiques ese token ni una versión debug.

## Ejecutar la aplicación

```powershell
flutter pub get
flutter run --dart-define=CENTRAL_SYNC_ENABLED=true
```

El modo compartido está habilitado por defecto; el parámetro queda explícito para que el comando sea fácil de identificar. Para compilar APK:

```powershell
flutter build apk --dart-define=CENTRAL_SYNC_ENABLED=true
```

Inicia sesión en dos teléfonos. Con internet verán el mismo catálogo, stock e historial. Descarga el catálogo antes de probar sin internet. Las ventas offline se guardan en SQLite y se envían automáticamente al recuperar conexión; también se pueden reintentar desde la pantalla Inicio.

## Migrar datos de una central SQLite existente

El importador antiguo de servidor usa Firebase Admin SDK y credenciales de cuenta de servicio. Es una herramienta administrativa separada de la app Spark. No pongas esas credenciales dentro del teléfono ni las subas a Git. Las ventas antiguas del SQLite del teléfono se importan manualmente desde Inventario con el administrador; no se vuelven a enviar automáticamente.

## Limitaciones de esta versión

Firestore protege el acceso con Authentication y reglas. Como el SDK corre en el dispositivo, estas reglas no sustituyen por completo un servidor confiable para revisar que un cajero no manipule precios o cantidades en una app modificada. Para locales pequeños y cobros simulados, la app conserva los precios registrados y aplica ventas mediante transacciones. Si más adelante se procesan pagos reales o se requiere protección fuerte frente a fraude, conviene añadir un servidor/Cloud Functions y revisar el plan de facturación con un adulto responsable.

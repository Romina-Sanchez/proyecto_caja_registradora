# Caja Registradora Inteligente

Aplicación Android para una tienda de demostración universitaria. Permite consultar un catálogo, reconocer productos con una foto, buscar manualmente o leer códigos de barras, armar un carrito, registrar cobros simulados y consultar inventario, ventas e historial.

## Arquitectura

- Flutter y Dart presentan la aplicación Android.
- SQLite (sqflite) conserva los datos locales en modo sin conexión.
- Firebase Authentication inicia sesión y emite los tokens que verifica el backend.
- Node.js y Express exponen la API central de catálogo, inventario y ventas.
- SQLite en el servidor es la fuente compartida cuando CENTRAL_SYNC_ENABLED=true.
- ML Kit detecta objetos y lee códigos de barras. Gemini propone coincidencias de productos a partir de una fotografía; la persona cajera debe revisar y confirmar.
- Los cobros con tarjeta y QR son simulados. No se procesa dinero real.

La guía de [arquitectura central y dos teléfonos](docs/inventario_central_multicajero.md), la [documentación de ventas](docs/ventas.md), el [catálogo demo](docs/catalogo.md), las [fuentes de fotografías](docs/product_image_sources.md), el [guion universitario](docs/guion_demostracion_universitaria.md) y la [lista de pruebas físicas multicajero](docs/prueba_fisica_multicajero.md) describen el estado y los pasos.

## Modos de datos

- Local: catálogo, inventario, ventas e historial viven en el SQLite del teléfono.
- Central: catálogo, stock, movimientos, cobros, ventas e historial se consultan y actualizan en la API/SQLite del servidor. La SQLite del teléfono funciona como caché y almacenamiento de comprobantes; no es la fuente de verdad.

Si la API central no responde, las operaciones centrales deben fallar con un mensaje. No se presentan como registradas localmente.

## Catálogo, imágenes y reconocimiento

El catálogo demo tiene 70 productos con IDs estables. No hay fotografías locales cuya coincidencia exacta y licencia se hayan podido verificar; por eso la cobertura fotográfica verificada es actualmente **0/70 (0%)**. ProductoImagen conserva el icono por categoría en Catálogo, tarjetas, detalles y resultados de búsqueda/escáner cuando falta una imagen.

El escáner permite una foto, detección local ML Kit, sugerencias Gemini, búsqueda manual y lectura de códigos de barras. Las coincidencias se confirman antes de agregarse. Gemini requiere una clave opcional configurada solo en el servidor. El cliente envía la imagen y un token Firebase al endpoint autenticado; nunca recibe la clave del proveedor. El flujo manual y la lectura local de códigos no requieren Gemini.

## Carrito, cobro e inventario

El carrito valida cantidades respecto al stock visible y calcula importes. Antes del cobro se presenta la confirmación. El backend simula el resultado del medio de pago y la app solo guarda una venta aprobada. En modo central, una transacción SQLite guarda venta, detalles, pago, movimiento y descuento de stock; claves de idempotencia y verificaciones de stock evitan procesar dos veces una solicitud o dejar saldos negativos. En modo local, SQLite aplica la misma protección dentro de la base del dispositivo.

Inventario registra entradas, salidas, ajustes, responsables y saldos anteriores/resultantes. El stock demo se inicia con una acción explícita, local o central; no se inicializa automáticamente al arrancar el servidor. Las acciones centrales administrativas verifican el UID en el backend mediante ADMIN_UIDS.

## Requisitos e instalación

1. Instala Flutter compatible con pubspec.yaml, Android SDK y Node.js 22.5 o posterior.
2. Configura Firebase para Android: habilita Email/Password, confirma el applicationId y prepara android/app/google-services.json y lib/firebase_options.dart.
3. En la raíz ejecuta:

       flutter pub get
       flutter analyze
       flutter test

4. Para el modo local:

       flutter run

5. Para el reconocimiento Gemini, configura opcionalmente GEMINI_API_KEY en backend/.env (solo en el servidor), inicia backend y apunta el cliente a la API con GEMINI_API_URL. En modo central usa la misma CENTRAL_API_URL. No pases una clave Gemini por dart-define ni la incluyas en una APK. Si la variable del servidor está vacía, foto/ML Kit, búsqueda manual y códigos de barras disponibles siguen funcionando; el endpoint devuelve que Gemini no está configurado.

## Backend central y dos teléfonos

Sigue la [guía paso a paso](docs/inventario_central_multicajero.md). En resumen: instala dependencias en backend/, configura Firebase Admin y ADMIN_UIDS con UID reales, inicia el servidor en el computador conectado a la misma Wi-Fi, abre TCP/3000 en la red privada y compila ambos teléfonos con la IP LAN de ese computador:

       flutter run --dart-define=CENTRAL_SYNC_ENABLED=true --dart-define=CENTRAL_API_URL=http://<IP-LAN>:3000 --dart-define=PAYMENTS_API_URL=http://<IP-LAN>:3000

La dirección localhost dentro de un teléfono apunta al propio teléfono, no al computador. El backend escucha en 0.0.0.0:3000. En la fecha de revisión, la interfaz Wi-Fi de la computadora de desarrollo reportó 10.89.246.166; vuelve a consultar ipconfig si cambia de red. El modo HTTP solo es apto para una red local de demostración y una compilación debug.

## Pruebas y compilación

       npm test --prefix backend
       flutter build apk --debug

Para compilar una APK central para los teléfonos de esta Wi-Fi, vuelve a comprobar la IPv4 con ipconfig y reemplaza la dirección si cambió:

       flutter build apk --debug --dart-define=CENTRAL_SYNC_ENABLED=true --dart-define=CENTRAL_API_URL=http://10.89.246.166:3000 --dart-define=PAYMENTS_API_URL=http://10.89.246.166:3000

Ambos comandos generan build/app/outputs/flutter-apk/app-debug.apk; el último build de esta etapa es el central. El archivo incluye configuración Firebase Android y la URL LAN, pero no una clave Gemini. El proyecto Firebase del cliente coincide con el backend. backend/.env y su cuenta de servicio Firebase Admin están configurados localmente; verifica que el UID que se usará para presentar esté en ADMIN_UIDS. La compilación no demuestra conexión real: todavía se necesita ejecutar el servidor y probar con dos teléfonos.

## Limitaciones conocidas

- 0/70 fotos exactas verificadas e incorporadas.
- El catálogo demo tiene los campos de código de barras vacíos; la lectura está implementada, pero estos productos no se pueden emparejar por barcode hasta cargar códigos reales verificados.
- Gemini requiere una clave opcional en el entorno privado del backend; la APK no lleva esa clave. Sin configuración, el reconocimiento visual no estará disponible.
- Tarjeta y QR son simulaciones académicas.
- El backend de demostración no está endurecido para Internet ni es un despliegue de producción.
- La sincronización automatizada tiene pruebas de API con dos identidades y solicitudes concurrentes; la verificación física con dos teléfonos sigue pendiente hasta ejecutarse en la Wi-Fi y las cuentas reales.

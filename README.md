# Caja Registradora Inteligente

Aplicación móvil desarrollada con Flutter para apoyar las operaciones de un minimarket de demostración académica. Permite consultar y administrar productos, identificar artículos mediante cámara, fotografía o código de barras, registrar compras y cobros simulados, y controlar el inventario y las ventas.

El proyecto contempla dos formas de funcionamiento: **modo local**, donde la información se guarda en el teléfono, y **modo central**, donde varios teléfonos comparten la información mediante una API ejecutada en una computadora dentro de la misma red local.

> **Alcance académico:** esta aplicación es un prototipo funcional para demostración universitaria. No es un sistema POS de producción ni procesa pagos bancarios reales.

---

## 1. Funcionalidades

### Acceso y usuarios
- Inicio de sesión mediante Firebase Authentication.
- Identificación de los usuarios que realizan las operaciones.
- Verificación de los tokens de Firebase en el backend.
- Los usuarios autenticados pueden consultar y operar sobre el catálogo y las funciones habituales del sistema.
- Algunas operaciones de configuración inicial, como la inicialización del inventario demo y la sincronización del catálogo, requieren que el UID esté autorizado en `ADMIN_UIDS`.

### Productos y catálogo
- Catálogo de demostración con 70 productos.
- Consulta y búsqueda de productos.
- Organización por categorías.
- Registro y edición de productos.
- Consulta de precios y existencias.
- Fotografías verificadas para dos productos:
  - `PROD035`: chocolate Sublime.
  - `PROD054`: Coca-Cola de 1,5 L.
- Los productos sin fotografía utilizan un icono representativo de su categoría.

### Escáner y reconocimiento
- Captura de fotografías mediante la cámara del dispositivo.
- Detección de objetos y lectura de códigos de barras mediante Google ML Kit.
- Reconocimiento y sugerencias de productos mediante Gemini, a través del backend.
- Búsqueda manual como alternativa.
- Confirmación de la coincidencia antes de agregar el producto al carrito.

Gemini es opcional. La clave `GEMINI_API_KEY` se configura exclusivamente en el entorno privado del backend. Nunca debe incorporarse a Flutter, a los argumentos `--dart-define` ni a la APK.

### Carrito y cobros
- Agregar y quitar productos del carrito.
- Modificar cantidades.
- Calcular subtotales y total de compra.
- Validar las cantidades respecto al stock disponible.
- Mostrar un resumen antes de confirmar el cobro.
- Registrar el resultado y generar el comprobante correspondiente.

Los medios de pago disponibles son:
- Efectivo.
- Tarjeta (simulación).
- Pago QR (simulación).

**Importante:** tarjeta y QR no se conectan con entidades bancarias ni procesan dinero real. Son simulaciones para la demostración académica.

### Inventario
- Consulta de existencias.
- Registro de entradas, salidas y ajustes.
- Registro de movimientos y sus responsables.
- Consulta de saldos anteriores y resultantes.
- Identificación de productos con stock bajo.
- Inicialización explícita del inventario de demostración.

### Ventas e información
- Registro de ventas.
- Historial de operaciones.
- Consulta de detalles de venta.
- Resumen de ventas.
- Identificación del usuario que realizó cada operación.
- Consulta compartida de información cuando se utiliza el modo central.

### Preferencias
- Modo claro y oscuro.
- Configuración y preferencias visuales de la aplicación.

---

## 2. Tecnologías utilizadas

| Tecnología | Uso en el proyecto |
|---|---|
| Flutter y Dart | Aplicación móvil e interfaz |
| SQLite / sqflite | Almacenamiento local y base de datos central |
| Node.js | Entorno de ejecución del backend |
| Express | API REST |
| Firebase Authentication | Inicio de sesión e identidad de usuarios |
| Firebase Admin | Verificación de tokens en el backend |
| Google ML Kit | Detección y lectura de códigos de barras |
| Gemini | Reconocimiento y sugerencias de productos a partir de fotografías |
| HTTP | Comunicación entre Flutter y la API |

---

## 3. Arquitectura y modos de funcionamiento

### Modo local

En este modo, la aplicación utiliza la base de datos SQLite del propio teléfono.

- Los productos, inventario y ventas se gestionan localmente.
- Los datos de un teléfono no se comparten automáticamente con los demás.
- No se necesita iniciar el backend central para utilizar las funciones locales.
- Las funciones que dependen del servicio Gemini requieren que el backend de reconocimiento esté disponible.

### Modo central multicajero

En este modo, varios teléfonos se conectan a una API central desarrollada con Node.js y Express.

La computadora ejecuta el backend y mantiene la base de datos SQLite central. Los teléfonos realizan solicitudes HTTP para consultar y actualizar la información compartida.

La arquitectura funciona de la siguiente manera:

```text
       TELÉFONO A                 TELÉFONO B
      Flutter App                Flutter App
           |                          |
           |       Wi-Fi local        |
           +------------+-------------+
                        |
                        v
              BACKEND NODE.JS
                  EXPRESS
                        |
             +----------+----------+
             |                     |
             v                     v
        SQLite central       Firebase Admin
             |
             v
      Catálogo, inventario,
       ventas y movimientos

       Gemini (opcional)
       mediante el backend
```

En el modo central:
- Los teléfonos consultan el mismo catálogo.
- Las operaciones de inventario se reflejan en la base central.
- Las ventas aprobadas actualizan el stock central.
- Los cajeros pueden consultar el historial y los resúmenes compartidos.
- El backend valida los precios y la disponibilidad del inventario.
- Se utilizan identificadores de idempotencia para evitar duplicaciones ante reintentos.

**Condición de funcionamiento actual:** la computadora que ejecuta el backend debe permanecer encendida y los teléfonos deben poder comunicarse con ella a través de la misma red local. Si el backend deja de estar disponible, las operaciones centrales no deben presentarse como ventas registradas.

El modo central actual no está publicado en Internet. No permite todavía utilizar el mismo inventario desde redes independientes sin una infraestructura de alojamiento adicional.

---

## 4. Requisitos

Para ejecutar el proyecto se necesita:

- Flutter y Dart compatibles con las versiones declaradas en `pubspec.yaml`.
- Android SDK y herramientas de compilación Android.
- Node.js compatible con la versión declarada en `backend/package.json`.
- npm.
- Un proyecto de Firebase configurado para Android.
- Firebase Authentication habilitado con el método de acceso utilizado por la aplicación.
- Para el modo central: una computadora y teléfonos conectados a la misma red local.
- Para el reconocimiento Gemini: una clave válida configurada en el backend.

---

## 5. Instalación y ejecución

### 5.1. Obtener las dependencias de Flutter

Desde la carpeta raíz del proyecto:

```powershell
flutter pub get
```

Configura Firebase para Android utilizando los archivos correspondientes al proyecto:

- `android/app/google-services.json`
- `lib/firebase_options.dart`

No publiques archivos de credenciales ni claves privadas en repositorios públicos.

### 5.2. Ejecutar en modo local

Desde la raíz:

```powershell
flutter run
```

En este modo cada dispositivo utiliza su propia base de datos local.

### 5.3. Preparar el backend central

Desde la carpeta `backend`:

```powershell
cd backend
npm ci
```

Configura las variables necesarias en `backend/.env`, tomando como referencia `backend/.env.example`.

Entre las configuraciones utilizadas se encuentran:

| Variable | Propósito |
|---|---|
| `PORT` | Puerto del servidor; en la demostración local se utiliza 3000 |
| `CENTRAL_DB_PATH` | Ruta de la base de datos SQLite central |
| `GOOGLE_CLOUD_PROJECT` | Identificador del proyecto Firebase |
| `GOOGLE_APPLICATION_CREDENTIALS` | Ruta al archivo privado de cuenta de servicio Firebase |
| `ADMIN_UIDS` | UID autorizados para operaciones administrativas específicas |
| `GEMINI_API_KEY` | Clave privada opcional para el reconocimiento Gemini |
| `GEMINI_MODEL` | Modelo Gemini, si se configura |

Los nombres y valores requeridos deben contrastarse con `backend/.env.example` y la configuración vigente del backend.

**Seguridad:** no compartas el archivo `.env`, la cuenta de servicio Firebase, tokens de acceso ni la clave Gemini. El archivo `.env` debe permanecer fuera de Git.

Inicia el backend:

```powershell
npm start
```

La API estará disponible en el puerto configurado. En la configuración habitual de demostración:

```text
http://localhost:3000
```

Comprueba su disponibilidad desde la computadora:

```text
http://localhost:3000/api/health
```

### 5.4. Conectar teléfonos al backend central

1. Conecta la computadora y los teléfonos a la misma red Wi-Fi.
2. En Windows ejecuta:

   ```powershell
   ipconfig
   ```

3. Identifica la dirección IPv4 de la interfaz Wi-Fi de la computadora.
4. Comprueba que el firewall permita la comunicación por el puerto 3000 en la red privada.
5. Desde el navegador del teléfono comprueba:

   ```text
   http://<IP-LAN>:3000/api/health
   ```

6. Compila la aplicación en modo central utilizando la dirección IPv4 actual:

   ```powershell
   flutter build apk --debug `
     --dart-define=CENTRAL_SYNC_ENABLED=true `
     --dart-define=CENTRAL_API_URL=http://<IP-LAN>:3000 `
     --dart-define=PAYMENTS_API_URL=http://<IP-LAN>:3000
   ```

7. Instala la APK en los teléfonos e inicia sesión con las cuentas Firebase correspondientes.

Reemplaza `<IP-LAN>` por la dirección IPv4 real de la computadora. No utilices `localhost` ni `10.0.2.2` en teléfonos físicos: esas direcciones no identifican a la computadora de la red.

La dirección IP puede cambiar al conectarse a otra red. En ese caso, vuelve a consultar `ipconfig` y compila o configura la aplicación con la dirección correcta.

---

## 6. Pruebas

### Pruebas de Flutter

Desde la raíz del proyecto:

```powershell
flutter analyze
flutter test
```

### Pruebas del backend

Desde la raíz del proyecto:

```powershell
npm test --prefix backend
```

### Verificación física multicajero

Para demostrar el funcionamiento central con dos o más teléfonos:

- Iniciar el backend en la computadora.
- Comprobar `/api/health` desde cada dispositivo.
- Iniciar sesión con cuentas Firebase.
- Consultar el mismo catálogo.
- Registrar un movimiento de inventario.
- Comprobar que el cambio se refleje en los otros teléfonos.
- Registrar una venta y verificar el descuento de stock.
- Consultar el historial y el resumen desde los demás dispositivos.

Las pruebas automatizadas no sustituyen las pruebas físicas. Los resultados deben registrarse después de ejecutar cada caso.

---

## 7. Estructura general del proyecto

```text
caja_registradora/
│
├── android/                  # Configuración Android
├── assets/
│   └── images/
│       └── products/         # Fotografías verificadas
│
├── backend/
│   ├── src/                  # Servidor, API y lógica central
│   ├── test/                 # Pruebas del backend
│   ├── .env.example          # Ejemplo de configuración
│   ├── package.json
│   └── README.md             # Instrucciones del backend
│
├── docs/                     # Documentación complementaria
│
├── lib/
│   ├── models/               # Modelos de datos
│   ├── screens/              # Pantallas
│   ├── services/             # Servicios y acceso a datos
│   └── widgets/              # Componentes reutilizables
│
├── test/                     # Pruebas de Flutter
├── pubspec.yaml
└── README.md
```

La estructura puede variar conforme a los últimos cambios del repositorio. Para conocer el detalle de cada módulo, revisar las carpetas `lib/`, `backend/src/` y `docs/`.

---

## 8. Limitaciones y alcance pendiente

El proyecto es una demostración académica y mantiene las siguientes limitaciones:

- El backend central se ejecuta actualmente desde una computadora en la red local.
- Los teléfonos que utilizan el modo central deben tener conectividad con esa computadora.
- No existe todavía un despliegue permanente del backend en Internet.
- No está implementado un modo offline central con cola de operaciones y sincronización posterior.
- Las operaciones locales y centrales son modos de funcionamiento diferentes; los datos locales de un teléfono no se sincronizan automáticamente con los demás.
- El inventario central utiliza SQLite y depende de la disponibilidad del backend.
- Tarjeta y QR son medios de pago simulados.
- La integración Gemini depende de una clave configurada en el backend.
- Solo dos productos cuentan con fotografías verificadas; los demás utilizan iconos por categoría.
- La lectura de códigos de barras está implementada, pero requiere que los productos tengan códigos válidos registrados para poder identificarlos directamente.
- El reconocimiento sugerido por IA requiere revisión y confirmación de la persona cajera.

Estas limitaciones no impiden demostrar las funciones implementadas dentro del alcance académico, pero deben explicarse durante la presentación.

---

## 9. Documentación complementaria

El directorio `docs/` contiene documentos de apoyo para el desarrollo y la demostración. Entre ellos se encuentran:

- Arquitectura central y funcionamiento multicajero.
- Documentación del catálogo.
- Documentación de ventas.
- Fuentes y licencias de fotografías.
- Protocolo de pruebas físicas multicajero.
- Guion de demostración universitaria.

También se puede consultar `backend/README.md` para conocer los endpoints, configuración y pruebas específicas del servidor.

---

## 10. Consideraciones para la demostración universitaria

Antes de presentar:

1. Comprobar que la aplicación inicia correctamente.
2. Verificar el acceso con Firebase.
3. Confirmar que el backend responde si se utilizará el modo central.
4. Comprobar que el catálogo y el inventario contienen los datos de demostración.
5. Realizar una venta de prueba.
6. Mostrar el comprobante, historial y actualización del inventario.
7. Si se presenta el funcionamiento multicajero, utilizar al menos dos teléfonos conectados a la misma red local.
8. Aclarar que los pagos con tarjeta y QR son simulados.
9. No mostrar credenciales, claves, tokens ni archivos privados.

**Caja Registradora Inteligente** es un prototipo académico que integra tecnologías móviles, almacenamiento de datos, autenticación, reconocimiento de productos y administración de ventas e inventario en un escenario de minimarket.

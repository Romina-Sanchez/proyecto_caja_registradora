# Caja Registradora

Aplicación Flutter para administrar un catálogo local de productos y registrar
ventas. El escáner toma una fotografía, usa ML Kit para detectar objetos y
compara el contenido con el catálogo de SQLite mediante Gemini.

## Clave de Gemini para desarrollo local

1. Crea una clave para Gemini API en Google AI Studio.
2. Desde la carpeta del proyecto, inicia la aplicación pasando la clave:

   ```powershell
   flutter run --dart-define=GEMINI_API_KEY=TU_CLAVE
   ```

   El modelo predeterminado es `gemini-3.5-flash-lite`. Se puede seleccionar
   otro modelo compatible con imágenes y `generateContent` mediante
   `--dart-define=GEMINI_MODEL=ID_DEL_MODELO`.

No escribas la clave en el código fuente ni la guardes en Git. `--dart-define`
sirve para probar localmente, pero **no protege la clave dentro de una
aplicación móvil distribuida**: alguien podría extraerla del binario. Para una
versión de producción, las llamadas deben pasar por un servicio backend que
mantenga la clave fuera de la aplicación.

## Probar el escáner

1. Ejecuta `flutter pub get` y luego `flutter run` con `GEMINI_API_KEY`.
2. Inicia sesión y confirma que haya productos activos en la sección Productos.
   La primera apertura de la base de datos SQLite agrega el catálogo inicial.
3. Abre Escanear, activa la cámara y fotografía un producto con la marca y la
   presentación visibles.
4. Revisa las coincidencias seguras y las alternativas. Puedes corregir el
   producto, ajustar unidades o buscarlo manualmente.
5. Pulsa **Confirmar y agregar**. El precio mostrado y el producto que se envía
   al carrito proceden del registro local de SQLite.

Si Gemini no encuentra el producto, no se agrega automáticamente. La búsqueda
manual permite seleccionar un producto del catálogo y también requiere la
confirmación final.

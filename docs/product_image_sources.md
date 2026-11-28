# Registro de fuentes de imágenes del catálogo

## Inventario actual

- Imágenes de producto locales añadidas para esta tarea: 0.
- Productos iniciales con fotografía verificada: 0 de 120.
- Productos iniciales que usan el respaldo por categoría: 120 de 120.
- Se conservaron los `imagenPath` que ya tuvieran productos guardados; no se sustituyeron ni se asignaron URLs nuevas.

No había fotos de productos en el repositorio. La consulta de búsqueda de Open Food Facts devolvió un error 503, así que no se pudieron comprobar imágenes exactas de producto y presentación. No se copió contenido de comercios ni de fabricantes sin una licencia de reutilización clara.

Open Food Facts requiere que las fotos que se aportan estén bajo Creative Commons Attribution ShareAlike y señala que no se suba material extraído de Internet sin derechos compatibles. Por eso, cuando se agreguen imágenes, cada archivo deberá ser una foto propia o tener permiso/licencia compatible; registrar su fuente, autor y licencia en este documento. Véase la [guía de licencia de imágenes de Open Food Facts](https://openfoodfacts.github.io/documentation/docs/Product-Opener/api/tutorial-uploading-photo-to-a-product/).

## Incorporación futura

Colocar archivos verificados en `assets/images/products/`, con nombres estables que incluyan el ID del producto, por ejemplo `PROD027_coca_cola_500ml.webp`. Guardar la ruta exacta en `Producto.imagenPath`. La carpeta está incluida en `pubspec.yaml`, por lo que sus recursos se empaquetan localmente y el catálogo no requiere Internet para mostrarlos. Las rutas URL existentes siguen siendo compatibles y sí requieren conexión.

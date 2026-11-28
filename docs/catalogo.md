# Catálogo de demostración

La base nueva contiene 120 productos de referencia: 50 productos que ya estaban en el proyecto y 70 productos añadidos (IDs `PROD051` a `PROD120`). En una base existente, la migración v3 inserta los productos que faltan y conserva los registros personalizados y los datos editados. La cantidad final puede ser mayor cuando ya existen productos propios.

Los precios iniciales son valores de demostración, no precios oficiales ni garantizados. Se pueden modificar desde el formulario de producto.

## Categorías normalizadas

- Bebidas
- Lácteos
- Abarrotes
- Snacks y galletas
- Limpieza
- Cuidado personal
- Hogar
- Cocina
- Otros

La migración convierte `Snacks` en `Snacks y galletas` y separa `Bebidas y lácteos` según el nombre del producto. Conserva los IDs y demás campos existentes.

## Imágenes

No había imágenes locales verificables en el proyecto y no se añadieron URL externas sin confirmar su origen y correspondencia. Por ello, 0 de los 120 productos iniciales tienen una imagen verificada y los 120 muestran el icono alternativo del catálogo. El formulario permite guardar una ruta local o URL, y las pantallas usan el icono alternativo si falta el recurso o falla la carga. El recuento y las reglas de fuentes están en [product_image_sources.md](product_image_sources.md).

No se asignaron códigos de barras a los productos iniciales porque no había datos confiables que verificar.

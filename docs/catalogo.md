# Catálogo de demostración

Una instalación nueva recibe 70 productos de demostración con IDs estables seleccionados del catálogo de 120. SQLite v4 reduce instalaciones existentes sin recrear la base: elimina solo las semillas descartadas que conservan todos sus valores originales. Las filas editadas se conservan como personalizadas y llevan `es_demo = 0`; los productos iniciales seleccionados se identifican con `es_demo = 1`. Las filas creadas manualmente conservan el valor predeterminado `es_demo = 0`.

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

Los 70 registros demo tienen el campo de código de barras vacío. La lectura con ML Kit está disponible, pero el catálogo demo no podrá reconocer esos productos por barcode hasta incorporar códigos reales comprobados. No se generaron códigos ficticios.

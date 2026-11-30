# Guion de demostración universitaria

## Antes de exponer

1. Elige modo central si ya están disponibles la Wi-Fi, la configuración Firebase Admin, dos cuentas y dos teléfonos; en caso contrario presenta claramente modo local en un teléfono.
2. Para modo central, sigue inventario_central_multicajero.md, valida /api/health desde ambos teléfonos y confirma que la persona administradora está incluida en ADMIN_UIDS.
3. No muestres tokens, claves de Gemini, credenciales de cuenta de servicio ni contraseñas en pantalla.
4. Si GEMINI_API_KEY no está configurada en el backend, usa la búsqueda manual o los códigos de barras y explica esa limitación.
5. El stock demo es ficticio y los pagos son simulados.

## Presentación (5–7 minutos)

1. Propósito y arquitectura: explica que la app registra ventas de una tienda de demostración. En modo local la base SQLite pertenece al teléfono; en modo central el backend Express y SQLite del computador comparten datos entre cajeros.
2. Inicio de sesión: entra con la primera cuenta Firebase. Para la prueba central, deja una segunda cuenta distinta abierta en el otro teléfono.
3. Catálogo: muestra categorías, filtros, búsqueda, precio, disponibilidad y tarjeta de producto. La cobertura actual de fotos verificadas es 0/70; el icono por categoría es intencional para no atribuir fotos de productos equivocados.
4. Escáner: muestra el encuadre y toma una foto del envase completo. Si Gemini está configurado, revisa las coincidencias/alternativas y confirma una. Como alternativa, escribe el nombre o lee el barcode; cualquier resultado requiere confirmación.
5. Carrito: agrega el producto, aumenta/disminuye unidades, revisa el límite de stock y el total antes de continuar.
6. Cobro: selecciona efectivo, tarjeta o QR. Aclara que tarjeta y QR simulan aprobación/rechazo y no mueven dinero real. Confirma el resumen antes de cobrar.
7. Comprobante e historial: enseña el resultado, el comprobante, la atribución del cajero y la venta en Historial.
8. Inventario: consulta el nuevo saldo y el movimiento automático de salida. Si eres administradora, registra una entrada o ajuste y muestra el historial de movimientos.
9. Resumen: compara cantidad de ventas, total, productos y medios de pago para el periodo seleccionado.
10. Multicajero (solo con dos dispositivos configurados): registra desde A una venta y verifica desde B que cambian stock, historial y resumen. Luego intenta dos ventas simultáneas sobre las últimas unidades; el backend debe aprobar solo la operación que conserva stock suficiente.

## Cierre y limitaciones

Indica si la sesión se mostró en modo local o central. Las pruebas automatizadas no reemplazan la demostración con dos teléfonos. El catálogo contiene 70 productos demo, actualmente sin fotos licenciadas verificadas. El reconocimiento Gemini necesita una clave configurada en backend/.env; nunca debe pasarse desde Flutter ni incluirse en una APK. Los cobros son simulados y el sistema no es un POS de producción.

# Prueba física multicajero con Firestore Spark

Antes de probar, habilita Authentication y Firestore, despliega únicamente las reglas y registra el UID de una cuenta como administrador en `admins/{UID}`. Sigue los pasos actualizados del README; no se necesitan Cloud Functions para ventas o inventario.

## Compartir datos en línea

1. Compila e instala la app en dos teléfonos con `--dart-define=CENTRAL_SYNC_ENABLED=true`.
2. Inicia sesión con cuentas diferentes y conexión a internet.
3. Desde el teléfono administrador, abre Inventario, sincroniza el catálogo y luego inicializa el inventario de demostración.
4. Comprueba que ambos teléfonos ven el mismo catálogo y stock.
5. Registra una venta en el primer teléfono y revisa el historial y el stock del segundo.
6. Confirma que las opciones de edición de catálogo e inventario solo aparecen para el administrador.

## Ventas offline y conflictos

1. En ambos teléfonos, inicia sesión y descarga el catálogo con conexión.
2. Desconecta internet y registra una venta. Debe aparecer localmente como pendiente.
3. Cierra y abre la aplicación; la venta debe seguir en historial local.
4. Reconecta internet y espera la sincronización automática o usa Reintentar en Inicio. Confirma que la venta aparece una sola vez en ambos teléfonos.
5. Para el conflicto, deja una unidad de un producto, desconecta los dos teléfonos y vende esa unidad desde ambos. Al reconectar, deben conservarse ambas ventas; una debe registrar faltante y aparecer un conflicto para revisar en Inventario.

Firestore aplica las transacciones cuando los celulares vuelven a estar conectados. Sin internet, los teléfonos no comparten sus ventas entre sí hasta sincronizar.

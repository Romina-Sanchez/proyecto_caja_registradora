# Firebase y uso multicajero

La central compartida usa Firestore y Cloud Functions; no se necesita una computadora servidora. Revisa la preparación Firebase en el README y despliega primero las reglas y funciones.

1. Crea dos usuarios en Firebase Authentication e inicia sesión en dos celulares conectados a internet.
2. Configura en Functions el UID de la cuenta administradora (`ADMIN_UIDS`).
3. En Inventario, usa Inicializar stock demo central una vez.
4. Comprueba que ambos celulares vean el mismo catálogo e inventario; realiza una venta en uno y confirma su reflejo en el otro.
5. Para una prueba offline, descarga el catálogo en ambos equipos, desconecta internet, registra una venta y cierra/reabre la app. Vuelve a conectar internet y usa el reintento automático o manual para confirmar que la venta aparece una vez en historial.
6. Para probar diferencias de stock, deja una unidad disponible, desconecta dos cajas y vende esa unidad desde ambas. Al sincronizar, revisa la alerta en Inventario, ajusta las existencias físicas y márcala revisada como administrador.

Sin internet las cajas no pueden compartir ventas al instante. Cada una continúa con su caché SQLite y la central recibe las ventas pendientes al reconectarse. Efectivo, tarjeta y QR son simulaciones; no se procesan pagos bancarios.

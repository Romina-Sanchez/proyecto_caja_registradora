# Inventario y resumen de ventas

## Datos y migración SQLite

La base pasa de la versión 5 a la 6. Se agregan `productos.stock_actual` y
`productos.stock_minimo` como enteros no negativos, ambos con valor inicial
explícito `0`. La actualización conserva las filas, identificadores, precios,
códigos, imágenes y demás datos existentes; no asigna stock ficticio ni crea
movimientos de apertura. Por eso, al instalar esta versión, las existencias
anteriores se consideran pendientes de conteo y se deben registrar mediante
una entrada o ajuste justificado antes de vender.

La tabla `movimientos_inventario` registra producto, tipo (`entrada`,
`salida_manual`, `ajuste` o `salida_venta`), cantidad, stock previo y resultante,
fecha, usuario y motivo. La modificación de existencias y la inserción del
movimiento se ejecutan en una transacción. La base rechaza cantidades y saldos
negativos. No hay movimientos de devolución implementados.

Los productos nuevos comienzan con stock cero. El formulario de producto
permite definir stock mínimo; el stock actual solo se cambia desde Inventario,
para que cada cambio tenga su movimiento de auditoría.

## Operación de inventario

Desde Productos se puede abrir Inventario o Resumen de ventas. Inventario
permite buscar, ver agotados o con pocas existencias, actualizar el mínimo,
registrar entradas, registrar salidas con motivo, ajustar el conteo y revisar
el historial. Los valores de demostración no se marcan como existencias reales.

En modo local, el carrito consulta el producto activo y el stock de SQLite. En
modo central, catálogo y saldo se consultan al backend; el servidor vuelve a
validar precio y existencias al cobrar y es la fuente de verdad. El saldo de
SQLite del teléfono centralizado solo sirve como instantánea y no autoriza una
venta. Reducir o quitar del carrito no requiere stock.

## Venta y descuento

Solo una respuesta aprobada de la API permite registrar una venta. En modo
local, la app valida y persiste venta, detalles, pago, decremento y movimiento
en una transacción SQLite local. En modo central, el backend valida precio y
stock y persiste esos datos en su transacción SQLite; la app guarda una
instantánea para el comprobante, pero no la usa como autoridad. La clave de
idempotencia del backend evita un segundo descuento en reintentos y su
transacción impide stock negativo ante ventas simultáneas.

Un rechazo, error de conexión o respuesta inválida no modifica SQLite ni el
stock. Si la API aprueba pero SQLite no puede completar el registro, el cobro
no se presenta como venta local completada; se informa el error. El backend de
pagos no fue modificado.

## Resumen

En modo local el resumen consulta ventas y detalles de SQLite del teléfono; en modo central los consulta en el backend para incluir a todos los cajeros. Ofrece Hoy,
Ayer, Últimos 7 días, Este mes y rango personalizado; calcula total, número de
ventas, promedio y unidades. También presenta distribución por medio de pago,
ventas diarias, productos más vendidos, unidades por categoría, productos con
movimientos de inventario y productos agotados/con stock bajo. Solo cuenta
ventas con estado de venta y pago `approved`. La actualización vuelve a
consultar SQLite; las ventas no se envían a un servicio de analítica externo.

## Pruebas manuales

1. En Productos, abre Inventario y registra una entrada con motivo; comprueba
   el saldo y el movimiento en el historial.
2. Registra una salida con motivo y un ajuste. Prueba una salida mayor al saldo:
   debe mostrarse un error y conservarse el stock anterior.
3. Intenta agregar al carrito más unidades que las disponibles, desde un
   producto, el lector de barras y el resultado fotográfico; todos deben
   mostrar el límite sin agregar parcialmente.
4. Registra un cobro aprobado y confirma el movimiento de venta y el nuevo
   saldo. Prueba un rechazo/error de red y confirma que carrito y stock se
   conserven.
5. Abre Resumen de ventas, cambia fechas y actualiza después de una nueva
   venta. El resumen debe incluir solo ventas aprobadas guardadas en SQLite.

La inicialización demo local o central no es un conteo físico ni representa
existencias reales. En modo central, la ejecuta una sola vez un administrador
desde Inventario y el backend impide repetirla. En una operación real, primero
se debe hacer el conteo físico y registrar la entrada o ajuste correspondiente.

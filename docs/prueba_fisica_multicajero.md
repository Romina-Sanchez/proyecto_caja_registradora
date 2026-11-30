# Prueba física multicajero (dos teléfonos)

Este protocolo valida la integración en una sola Wi-Fi. No queda completado por compilar APKs ni por pasar las pruebas automatizadas.

## Preparación

1. Conecta la computadora y los teléfonos A y B a la misma Wi-Fi. Evita redes de invitados con aislamiento de clientes.
2. En la computadora vuelve a ejecutar ipconfig y anota la IPv4 de Wi-Fi. En esta sesión se observó 10.89.246.166; vuelve a ejecutar ipconfig antes de compilar y sustituye la dirección en los siguientes comandos si cambió.
3. Revisa backend/.env localmente (sin copiar credenciales al chat ni al repositorio): PORT=3000, CENTRAL_DB_PATH, GOOGLE_CLOUD_PROJECT, GOOGLE_APPLICATION_CREDENTIALS y ADMIN_UIDS.
4. En Firebase Console > Authentication > Users identifica dos cuentas distintas. El UID de la cuenta administradora debe pertenecer a ADMIN_UIDS.
5. Inicia desde la carpeta backend:

       npm start

6. En la computadora consulta http://localhost:3000/api/health. Desde el navegador de cada teléfono consulta http://10.89.246.166:3000/api/health. Espera ok=true y storage=sqlite en los tres.
7. Compila una APK debug central con la IP anotada:

       flutter build apk --debug --dart-define=CENTRAL_SYNC_ENABLED=true --dart-define=CENTRAL_API_URL=http://10.89.246.166:3000 --dart-define=PAYMENTS_API_URL=http://10.89.246.166:3000

8. Instala la misma APK en ambos teléfonos. Esta build permite HTTP solo en debug y requiere que la computadora siga usando esa IP. Para habilitar Gemini opcionalmente, configura la clave en backend/.env y reinicia el backend; nunca la pases con dart-define.

## Casos y resultados esperados

| Paso | Acción | Resultado esperado |
|---|---|---|
| Inicio de sesión | Inicia en A y B con cuentas Firebase diferentes. | Ambas sesiones se autentican; el UID y nombre atribuidos a cada venta son distintos. |
| Sesión/permiso | A y B consultan Inventario. | La API devuelve la misma identidad por sesión. Solo el UID de ADMIN_UIDS ve/ejecuta operaciones de administrador. |
| Stock inicial | Admin ejecuta Inicializar stock demo central una sola vez. | Se crean los 70 productos demo; un segundo intento no repite movimientos. |
| Catálogo | Busca en ambos teléfonos el mismo producto y actualiza la pantalla. | Mismo catálogo y precio central. |
| Venta A | A cobra una unidad de un producto con stock mayor a cero. | Se guarda una venta central aprobada y el backend descuenta una unidad una sola vez. |
| Actualización B | B actualiza Inventario o consulta el producto. | El saldo central aparece reducido en una unidad. |
| Historial | A y B abren/actualizan Historial. | Ambos ven la venta, con el cajero A y el detalle correctos. |
| Resumen | A y B actualizan Resumen. | Coinciden cantidad, total, producto y medio simulado. |
| Movimientos | Admin registra una entrada con motivo. Consulta en B el movimiento del producto. | El stock aumenta una vez y el movimiento central incluye responsable, motivo y saldo anterior/resultante. |
| Reintento | Reenvía la misma solicitud con la misma clave de idempotencia, si se puede simular el reintento. | La respuesta original se recupera; no se duplica venta ni descuento. |
| Venta simultánea | Deja una unidad central, toca cobrar la misma unidad en A y B al mismo tiempo. | Se aprueba como máximo una venta; la otra recibe stock insuficiente o rechazo simulado; el saldo no baja de cero y existe como máximo un descuento. |

La aprobación de tarjeta/QR es simulada y puede fallar según SIMULATION_APPROVAL_RATE. Para que el caso simultáneo sea determinista, el responsable puede establecer temporalmente SIMULATION_APPROVAL_RATE=1 en backend/.env y reiniciar antes de la prueba; no es una credencial y debe restaurarse al terminar.

## Registro

Anota fecha, IPv4, resultado de /api/health, cuenta A, cuenta B, UID admin confirmado (no publiques tokens), stock antes/después, ID de venta, historial/resumen y resultado de simultaneidad. Reporta fallas con códigos HTTP y texto sin tokens ni claves. No marques la prueba completa hasta ejecutar todos los casos en ambos teléfonos.

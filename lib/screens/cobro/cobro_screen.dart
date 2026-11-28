import 'package:flutter/material.dart';

import '../../models/venta.dart';
import '../../services/carrito_service.dart';
import '../../widgets/producto_imagen.dart';
import '../ventas/comprobante_screen.dart';
import '../ventas/historial_screen.dart';
import 'procesar_cobro_screen.dart';

class PantallaCobro extends StatelessWidget {
  const PantallaCobro({super.key});

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: carritoService,
      builder: (context, child) {
        final items = carritoService.items;

        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Resumen de compra',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontSize: 26, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Historial de ventas',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const HistorialScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.history),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${carritoService.cantidadProductos} unidades en tu carrito',
                style: TextStyle(color: colores.onSurfaceVariant, fontSize: 14),
              ),
              const SizedBox(height: 20),

              Expanded(
                child: items.isEmpty
                    ? _construirCarritoVacio()
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final producto = item.producto;

                          return Card(
                            elevation: 0,
                            color: colores.surfaceContainerLow,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      ProductoImagen(
                                        producto: producto,
                                        width: 48,
                                        height: 48,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              producto.nombre,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              '${producto.precioFormateado} por unidad',
                                              style: TextStyle(
                                                color: colores.onSurfaceVariant,
                                                fontSize: 13,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              'Existencias: ${producto.stockActual}',
                                              style: TextStyle(
                                                color: producto.agotado
                                                    ? colores.error
                                                    : colores.onSurfaceVariant,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Eliminar producto',
                                        onPressed: () {
                                          carritoService.eliminarProducto(
                                            producto.id,
                                          );
                                        },
                                        icon: Icon(
                                          Icons.delete_outline,
                                          color: colores.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      const Text(
                                        'Cantidad',
                                        style: TextStyle(fontSize: 14),
                                      ),
                                      const Spacer(),
                                      IconButton(
                                        onPressed: () {
                                          carritoService.reducirCantidad(
                                            producto.id,
                                          );
                                        },
                                        icon: Icon(Icons.remove_circle_outline),
                                      ),
                                      Text(
                                        '${item.cantidad}',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () => _aumentarCantidad(
                                          context,
                                          producto.id,
                                        ),
                                        icon: Icon(
                                          Icons.add_circle_outline,
                                          color: colores.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'S/ ${(item.subtotalCentimos / 100).toStringAsFixed(2)}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),

              const SizedBox(height: 16),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colores.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TOTAL A PAGAR',
                      style: TextStyle(
                        color: colores.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      carritoService.totalFormateado,
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: colores.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: items.isEmpty
                            ? null
                            : () => _abrirProcesador(context),
                        icon: const Icon(Icons.payment),
                        label: const Text('Continuar al pago'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colores.primary,
                          foregroundColor: colores.onPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _construirCarritoVacio() {
    return Builder(
      builder: (context) {
        final colores = Theme.of(context).colorScheme;
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.shopping_cart_outlined,
                size: 76,
                color: colores.outline,
              ),
              const SizedBox(height: 16),
              Text(
                'Tu carrito está vacío',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Escanea o agrega productos para comenzar.',
                textAlign: TextAlign.center,
                style: TextStyle(color: colores.onSurfaceVariant),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _abrirProcesador(BuildContext context) async {
    final venta = await Navigator.of(context).push<Venta>(
      MaterialPageRoute(builder: (_) => const ProcesarCobroScreen()),
    );
    if (venta == null || !context.mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => ComprobanteScreen(venta: venta)));
  }

  Future<void> _aumentarCantidad(
    BuildContext context,
    String productoId,
  ) async {
    try {
      final error = await carritoService.aumentarCantidad(productoId);
      if (error != null && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo validar el stock.')),
        );
      }
    }
  }
}

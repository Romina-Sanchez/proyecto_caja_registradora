import 'package:flutter/material.dart';

import '../../services/carrito_service.dart';
import '../../services/configuracion_service.dart';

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
              Text(
                'Resumen de compra',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${carritoService.cantidadProductos} unidades en tu carrito',
                style: TextStyle(
                  color: colores.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 20),

              Expanded(
                child: items.isEmpty
                    ? _construirCarritoVacio()
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: 10),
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
                                      Container(
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          color: colores.surfaceContainerHighest,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Icon(
                                          Icons.shopping_bag_outlined,
                                          color: colores.primary,
                                          size: 26,
                                        ),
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
                                        icon: Icon(
                                          Icons.remove_circle_outline,
                                        ),
                                      ),
                                      Text(
                                        '${item.cantidad}',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () {
                                          carritoService.aumentarCantidad(
                                            producto.id,
                                          );
                                        },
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
                            : () => _mostrarMetodosPago(context),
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
    return Builder(builder: (context) {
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
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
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
    });
  }

  Future<void> _mostrarMetodosPago(BuildContext context) async {
    const opciones = {
      'efectivo': ('Efectivo', Icons.money),
      'tarjeta': ('Tarjeta', Icons.credit_card),
      'billetera_digital': ('Billetera digital', Icons.account_balance_wallet_outlined),
    };
    final activos = ConfiguracionService.metodosPago.value.entries
        .where((entry) => entry.value)
        .map((entry) => entry.key)
        .toList();

    if (activos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Activa al menos un método de pago en Ajustes.'),
        ),
      );
      return;
    }

    final seleccionado = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Método de pago',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            for (final clave in activos)
              ListTile(
                leading: Icon(opciones[clave]!.$2),
                title: Text(opciones[clave]!.$1),
                onTap: () => Navigator.pop(context, clave),
              ),
          ],
        ),
      ),
    );
    if (seleccionado == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Método seleccionado: ${opciones[seleccionado]!.$1}.')),
    );
  }
}

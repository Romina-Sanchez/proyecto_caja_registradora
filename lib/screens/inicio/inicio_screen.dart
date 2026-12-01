import 'package:flutter/material.dart';

import '../escanner/escanner_screen.dart';
import '../cobro/cobro_screen.dart';
import '../productos/productos_screen.dart';
import '../ajustes/ajustes_screen.dart';
import '../../services/central_api_service.dart';
import '../../services/sincronizacion_ventas_service.dart';

class InicioScreen extends StatefulWidget {
  const InicioScreen({super.key});

  @override
  State<InicioScreen> createState() => _InicioScreenState();
}

class _InicioScreenState extends State<InicioScreen> {
  static int _ultimaPaginaSeleccionada = 0;
  late int paginaActual = _ultimaPaginaSeleccionada;

  final List<Widget> paginas = const [
    PantallaEscaneo(),
    PantallaCobro(),
    ProductosScreen(),
    PantallaAjustes(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (centralSyncEnabled)
              AnimatedBuilder(
                animation: SincronizacionVentasService.instance,
                builder: (context, _) {
                  final sync = SincronizacionVentasService.instance;
                  if (sync.pendientes == 0 &&
                      sync.conflictos == 0 &&
                      sync.error == null &&
                      !sync.sincronizando) {
                    return const SizedBox.shrink();
                  }
                  final colors = Theme.of(context).colorScheme;
                  return Container(
                    width: double.infinity,
                    color: sync.conflictos > 0
                        ? colors.errorContainer
                        : colors.secondaryContainer,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        if (sync.sincronizando)
                          const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Icon(
                            sync.conflictos > 0
                                ? Icons.warning_amber_rounded
                                : Icons.cloud_upload_outlined,
                            size: 19,
                          ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            sync.conflictos > 0
                                ? '${sync.conflictos} venta(s) sincronizada(s) con diferencia de stock. Revisa Inventario.'
                                : sync.error != null
                                ? '${sync.pendientes} venta(s) pendiente(s) de sincronizar.'
                                : '${sync.pendientes} venta(s) pendiente(s) de sincronizar.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        TextButton(
                          onPressed: sync.sincronizando
                              ? null
                              : sync.sincronizarAhora,
                          child: Text(
                            sync.sincronizando ? 'Enviando' : 'Reintentar',
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            Expanded(
              child: IndexedStack(index: paginaActual, children: paginas),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: paginaActual,
        onDestinationSelected: (index) {
          setState(() {
            paginaActual = index;
            _ultimaPaginaSeleccionada = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.document_scanner_outlined),
            selectedIcon: Icon(Icons.document_scanner),
            label: 'Escanear',
          ),
          NavigationDestination(
            icon: Icon(Icons.point_of_sale_outlined),
            selectedIcon: Icon(Icons.point_of_sale),
            label: 'Cobro',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Productos',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Ajustes',
          ),
        ],
      ),
    );
  }
}

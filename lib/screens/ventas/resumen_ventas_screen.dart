import 'package:flutter/material.dart';

import '../../models/resumen_ventas.dart';
import '../../services/resumen_ventas_service.dart';

class ResumenVentasScreen extends StatefulWidget {
  const ResumenVentasScreen({super.key});
  @override
  State<ResumenVentasScreen> createState() => _ResumenVentasScreenState();
}

class _ResumenVentasScreenState extends State<ResumenVentasScreen> {
  final _service = ResumenVentasService();
  String _periodo = 'hoy';
  DateTime? _personalizadoDesde;
  DateTime? _personalizadoHasta;
  late DateTime _desde;
  late DateTime _hasta;
  late Future<ResumenVentas> _future;

  @override
  void initState() {
    super.initState();
    final (desde, hasta) = _rango('hoy');
    _desde = desde;
    _hasta = hasta;
    _future = _cargar();
  }

  Future<ResumenVentas> _cargar() =>
      _service.obtenerResumen(desde: _desde, hasta: _hasta);

  void _actualizar() => setState(() => _future = _cargar());

  (DateTime, DateTime) _rango(String id) {
    final hoy = DateTime.now();
    final inicioHoy = DateTime(hoy.year, hoy.month, hoy.day);
    return switch (id) {
      'ayer' => (
        inicioHoy.subtract(const Duration(days: 1)),
        inicioHoy.subtract(const Duration(days: 1)),
      ),
      '7dias' => (inicioHoy.subtract(const Duration(days: 6)), inicioHoy),
      'mes' => (DateTime(hoy.year, hoy.month), inicioHoy),
      'personalizado' => (
        _personalizadoDesde ?? inicioHoy,
        _personalizadoHasta ?? inicioHoy,
      ),
      _ => (inicioHoy, inicioHoy),
    };
  }

  Future<void> _cambiarPeriodo(String? periodo) async {
    if (periodo == null) return;
    if (periodo == 'personalizado') {
      final elegido = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime.now(),
        initialDateRange: DateTimeRange(
          start: _personalizadoDesde ?? DateTime.now(),
          end: _personalizadoHasta ?? DateTime.now(),
        ),
        helpText: 'Elige el rango de ventas',
      );
      if (elegido == null || !mounted) return;
      _personalizadoDesde = DateTime(
        elegido.start.year,
        elegido.start.month,
        elegido.start.day,
      );
      _personalizadoHasta = DateTime(
        elegido.end.year,
        elegido.end.month,
        elegido.end.day,
      );
    }
    setState(() {
      _periodo = periodo;
      final (desde, hasta) = _rango(periodo);
      _desde = desde;
      _hasta = hasta;
      _future = _cargar();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Resumen de ventas'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _actualizar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<ResumenVentas>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('No se pudo leer el resumen local.'),
                  TextButton.icon(
                    onPressed: _actualizar,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            );
          }
          final summary = snapshot.data!;
          return RefreshIndicator(
            onRefresh: () async => _actualizar(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Ventas completadas guardadas en este dispositivo',
                      ),
                    ),
                    DropdownButton<String>(
                      value: _periodo,
                      items: const [
                        DropdownMenuItem(value: 'hoy', child: Text('Hoy')),
                        DropdownMenuItem(value: 'ayer', child: Text('Ayer')),
                        DropdownMenuItem(
                          value: '7dias',
                          child: Text('Últimos 7 días'),
                        ),
                        DropdownMenuItem(value: 'mes', child: Text('Este mes')),
                        DropdownMenuItem(
                          value: 'personalizado',
                          child: Text('Rango'),
                        ),
                      ],
                      onChanged: _cambiarPeriodo,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _indicador(
                      theme,
                      'Total vendido',
                      _dinero(summary.totalCentimos),
                      Icons.payments_outlined,
                    ),
                    _indicador(
                      theme,
                      'Ventas completadas',
                      '${summary.ventasCompletadas}',
                      Icons.receipt_long_outlined,
                    ),
                    _indicador(
                      theme,
                      'Promedio por venta',
                      _dinero(summary.promedioCentimos),
                      Icons.calculate_outlined,
                    ),
                    _indicador(
                      theme,
                      'Unidades vendidas',
                      '${summary.unidadesVendidas}',
                      Icons.shopping_basket_outlined,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _barras(
                  theme,
                  'Evolución diaria',
                  summary.evolucionDiaria,
                  valor: (d) => d.importeCentimos,
                  texto: (d) => _dinero(d.importeCentimos),
                ),
                _barras(
                  theme,
                  'Ventas por medio de pago',
                  summary.porMedioPago,
                  valor: (d) => d.importeCentimos,
                  texto: (d) => '${_dinero(d.importeCentimos)} · ${d.cantidad}',
                ),
                _lista(
                  theme,
                  'Ventas por cajero',
                  summary.porCajero,
                  (d) => '${d.cantidad} ventas · ${_dinero(d.importeCentimos)}',
                ),
                _barras(
                  theme,
                  'Unidades vendidas por categoría',
                  summary.unidadesPorCategoria,
                  valor: (d) => d.cantidad,
                  texto: (d) => '${d.cantidad} unidades',
                ),
                _lista(
                  theme,
                  'Productos más vendidos',
                  summary.productosMasVendidos,
                  (d) =>
                      '${d.cantidad} unidades · ${_dinero(d.importeCentimos)}',
                ),
                _lista(
                  theme,
                  'Mayor movimiento de inventario',
                  summary.movimientosPorProducto,
                  (d) =>
                      '${d.cantidad} movimientos · ${d.importeCentimos} unidades',
                ),
                _stock(theme, summary.stockBajo),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'El resumen usa únicamente ventas aprobadas persistidas en SQLite. La consulta no requiere conexión a la API.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _indicador(
    ThemeData theme,
    String title,
    String value,
    IconData icon,
  ) {
    final width = (MediaQuery.sizeOf(context).width - 42) / 2;
    return SizedBox(
      width: width,
      child: Card(
        color: theme.colorScheme.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: theme.colorScheme.onPrimaryContainer),
              const SizedBox(height: 10),
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              Text(
                title,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _barras(
    ThemeData theme,
    String title,
    List<DatoResumen> data, {
    required int Function(DatoResumen) valor,
    required String Function(DatoResumen) texto,
  }) {
    final maxValue = data.fold<int>(
      0,
      (current, item) => valor(item) > current ? valor(item) : current,
    );
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            if (data.isEmpty)
              const Text('Sin datos para este periodo.')
            else
              for (final item in data)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.etiqueta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(texto(item), style: theme.textTheme.labelMedium),
                        ],
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        value: maxValue == 0 ? 0 : valor(item) / maxValue,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(8),
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _lista(
    ThemeData theme,
    String title,
    List<DatoResumen> data,
    String Function(DatoResumen) subtitle,
  ) => Card(
    color: theme.colorScheme.surfaceContainerLow,
    margin: const EdgeInsets.only(bottom: 10),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          if (data.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Sin datos para este periodo.'),
            ),
          for (var i = 0; i < data.length; i++)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(radius: 15, child: Text('${i + 1}')),
              title: Text(data[i].etiqueta),
              subtitle: Text(subtitle(data[i])),
            ),
        ],
      ),
    ),
  );

  Widget _stock(ThemeData theme, List<EstadoStockResumen> products) => Card(
    color: theme.colorScheme.surfaceContainerLow,
    margin: const EdgeInsets.only(bottom: 10),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Productos con pocas existencias',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          if (products.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('No hay productos agotados ni bajo el mínimo.'),
            ),
          for (final product in products)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                product.agotado
                    ? Icons.error_outline
                    : Icons.warning_amber_outlined,
                color: product.agotado
                    ? theme.colorScheme.error
                    : theme.colorScheme.tertiary,
              ),
              title: Text(product.nombre),
              trailing: Text(
                product.agotado
                    ? 'Agotado'
                    : '${product.stockActual} / ${product.stockMinimo}',
              ),
            ),
        ],
      ),
    ),
  );

  String _dinero(int centimos) => 'S/ ${(centimos / 100).toStringAsFixed(2)}';
}

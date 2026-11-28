import 'package:flutter/material.dart';

import '../../models/venta.dart';
import '../../services/ventas_service.dart';
import 'comprobante_screen.dart';

class HistorialScreen extends StatefulWidget {
  const HistorialScreen({super.key});

  @override
  State<HistorialScreen> createState() => _HistorialScreenState();
}

class _HistorialScreenState extends State<HistorialScreen> {
  final _service = VentasService();
  DateTime? _dia;
  String _estado = 'Todos';
  late Future<List<Venta>> _ventas;

  @override
  void initState() {
    super.initState();
    _ventas = _cargar();
  }

  @override
  void dispose() {
    _service.close();
    super.dispose();
  }

  Future<List<Venta>> _cargar() =>
      _service.obtenerHistorial(desde: _dia, hasta: _dia, estado: _estado);

  void _actualizar() => setState(() => _ventas = _cargar());

  Future<void> _elegirDia() async {
    final value = await showDatePicker(
      context: context,
      initialDate: _dia ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      helpText: 'Filtrar ventas por fecha',
    );
    if (value != null && mounted) {
      setState(() => _dia = value);
      _actualizar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historial de ventas'),
        actions: [
          IconButton(
            tooltip: 'Filtrar por fecha',
            onPressed: _elegirDia,
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          if (_dia != null)
            IconButton(
              tooltip: 'Quitar fecha',
              onPressed: () {
                setState(() => _dia = null);
                _actualizar();
              },
              icon: const Icon(Icons.filter_alt_off_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _dia == null
                        ? 'Todas las fechas'
                        : 'Fecha: ${_fechaCorta(_dia!)}',
                  ),
                ),
                DropdownButton<String>(
                  value: _estado,
                  items: const [
                    DropdownMenuItem(
                      value: 'Todos',
                      child: Text('Todos los estados'),
                    ),
                    DropdownMenuItem(
                      value: 'approved',
                      child: Text('Aprobadas'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _estado = value);
                      _actualizar();
                    }
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Venta>>(
              future: _ventas,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('No se pudo abrir el historial local.'),
                        TextButton.icon(
                          onPressed: _actualizar,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  );
                }
                final ventas = snapshot.data ?? [];
                if (ventas.isEmpty) {
                  return const Center(
                    child: Text('Todavía no hay ventas registradas.'),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => _actualizar(),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: ventas.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final venta = ventas[index];
                      return Card(
                        color: colors.surfaceContainerLow,
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: colors.primaryContainer,
                            child: Icon(
                              Icons.receipt_long_outlined,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                          title: Text(
                            'Operación ${_recortarId(venta.id)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${_fechaHora(venta.fecha)} · ${_nombreMedio(venta.medioPago)} · ${venta.cajeroNombre ?? venta.cajeroUid}\n${_estadoNombre(venta.estado)}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          isThreeLine: true,
                          trailing: Text(
                            _dinero(venta.totalCentimos),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ComprobanteScreen(venta: venta),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _fechaCorta(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  String _fechaHora(DateTime d) =>
      '${_fechaCorta(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  String _dinero(int c) => 'S/ ${(c / 100).toStringAsFixed(2)}';
  String _recortarId(String id) => id.length > 14 ? id.substring(0, 14) : id;
  String _nombreMedio(String m) => switch (m) {
    'cash' => 'Efectivo',
    'card' => 'Tarjeta simulada',
    'qr' => 'QR simulado',
    _ => m,
  };
  String _estadoNombre(String e) => e == 'approved' ? 'Aprobada' : e;
}

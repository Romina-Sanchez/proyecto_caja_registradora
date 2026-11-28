import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/venta.dart';
import '../../services/ventas_service.dart';

class ComprobanteScreen extends StatefulWidget {
  final Venta venta;
  const ComprobanteScreen({super.key, required this.venta});

  @override
  State<ComprobanteScreen> createState() => _ComprobanteScreenState();
}

class _ComprobanteScreenState extends State<ComprobanteScreen> {
  final _service = VentasService();
  late Venta _venta = widget.venta;
  bool _cargando = false;
  String? _errorCarga;

  @override
  void initState() {
    super.initState();
    if (_venta.detalles.isEmpty) _cargarDetalle();
  }

  @override
  void dispose() {
    _service.close();
    super.dispose();
  }

  Future<void> _cargarDetalle() async {
    setState(() => _cargando = true);
    try {
      final venta = await _service.obtenerVenta(widget.venta.id);
      if (mounted && venta != null) setState(() => _venta = venta);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorCarga = 'No se pudo cargar el detalle de la venta.',
        );
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  String _shareText() {
    final lines = <String>[
      '$_tienda — COMPROBANTE DE VENTA',
      'Operación: ${_venta.id}',
      'Fecha: ${_fechaHora(_venta.fecha)}',
      'Cajero: ${_venta.cajeroNombre ?? _venta.cajeroUid}',
      'Estado: ${_venta.estado == 'approved' ? 'Aprobada' : _venta.estado}',
      '',
      ..._venta.detalles.map(
        (d) =>
            '${d.nombreHistorico} | ${d.cantidad} × ${_dinero(d.precioUnitarioCentimos)} = ${_dinero(d.subtotalCentimos)}',
      ),
      '',
      'Subtotal: ${_dinero(_venta.subtotalCentimos)}',
      'Total: ${_dinero(_venta.totalCentimos)}',
      'Medio: ${_medio(_venta.medioPago)}',
      if (_venta.medioPago == 'cash')
        'Recibido: ${_dinero(_venta.importeRecibidoCentimos)}',
      if (_venta.medioPago == 'cash')
        'Vuelto: ${_dinero(_venta.vueltoCentimos)}',
      '',
      'Documento informativo. No es comprobante tributario ni factura electrónica.',
    ];
    return lines.join('\n');
  }

  String get _tienda => const String.fromEnvironment(
    'STORE_NAME',
    defaultValue: 'Caja inteligente',
  );

  Future<void> _compartir() async {
    try {
      await Share.share(_shareText(), subject: 'Comprobante ${_venta.id}');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo abrir la opción para compartir.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comprobante'),
        actions: [
          IconButton(
            tooltip: 'Compartir comprobante',
            onPressed: _compartir,
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      body: _cargando && _venta.detalles.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (_errorCarga != null)
                  Card(
                    color: colors.errorContainer,
                    child: ListTile(
                      title: Text(
                        _errorCarga!,
                        style: TextStyle(color: colors.onErrorContainer),
                      ),
                      trailing: IconButton(
                        tooltip: 'Reintentar',
                        onPressed: _cargarDetalle,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  ),
                Card(
                  color: colors.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Column(
                            children: [
                              Icon(
                                Icons.storefront_outlined,
                                size: 36,
                                color: colors.primary,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _tienda,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const Text(
                                'Comprobante informativo · no tributario',
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 32),
                        _dato('Operación', _venta.id),
                        _dato('Fecha y hora', _fechaHora(_venta.fecha)),
                        _dato(
                          'Cajero',
                          _venta.cajeroNombre ?? _venta.cajeroUid,
                        ),
                        _dato(
                          'Estado',
                          _venta.estado == 'approved'
                              ? 'Aprobada'
                              : _venta.estado,
                        ),
                        const Divider(height: 28),
                        Text(
                          'Productos',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        if (_venta.detalles.isEmpty)
                          const Text(
                            'Este registro no contiene detalles disponibles.',
                          )
                        else
                          for (final detalle in _venta.detalles)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    detalle.nombreHistorico,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      Text(
                                        '${detalle.cantidad} × ${_dinero(detalle.precioUnitarioCentimos)}',
                                      ),
                                      const Spacer(),
                                      Text(_dinero(detalle.subtotalCentimos)),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                        const Divider(height: 28),
                        _dato('Subtotal', _dinero(_venta.subtotalCentimos)),
                        _dato(
                          'Total',
                          _dinero(_venta.totalCentimos),
                          bold: true,
                        ),
                        _dato('Medio de pago', _medio(_venta.medioPago)),
                        if (_venta.medioPago == 'cash')
                          _dato(
                            'Importe recibido',
                            _dinero(_venta.importeRecibidoCentimos),
                          ),
                        if (_venta.medioPago == 'cash')
                          _dato('Vuelto', _dinero(_venta.vueltoCentimos)),
                        if (_venta.medioPago != 'cash')
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              'Pago de tarjeta/QR simulado. No se realizó una transacción real.',
                              style: TextStyle(
                                color: colors.tertiary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        const SizedBox(height: 18),
                        const Center(
                          child: Text(
                            'No es factura electrónica ni comprobante tributario.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _compartir,
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Compartir comprobante'),
                ),
              ],
            ),
    );
  }

  Widget _dato(String titulo, String valor, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 118, child: Text(titulo)),
        Expanded(
          child: Text(
            valor,
            textAlign: TextAlign.end,
            style: bold
                ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)
                : null,
          ),
        ),
      ],
    ),
  );

  String _dinero(int cents) => 'S/ ${(cents / 100).toStringAsFixed(2)}';
  String _medio(String method) => switch (method) {
    'cash' => 'Efectivo',
    'card' => 'Tarjeta (simulada)',
    'qr' => 'Pago QR (simulado)',
    _ => method,
  };
  String _fechaHora(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

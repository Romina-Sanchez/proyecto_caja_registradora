import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/carrito_service.dart';
import '../../services/configuracion_service.dart';
import '../../services/ventas_service.dart';
import '../../services/central_api_service.dart';
import '../../services/sincronizacion_ventas_service.dart';

class ProcesarCobroScreen extends StatefulWidget {
  const ProcesarCobroScreen({super.key});

  @override
  State<ProcesarCobroScreen> createState() => _ProcesarCobroScreenState();
}

class _ProcesarCobroScreenState extends State<ProcesarCobroScreen> {
  final _ventas = VentasService();
  final _recibidoController = TextEditingController();
  List<MedioPagoApi> _medios = [];
  String? _medioSeleccionado;
  bool _cargandoMedios = true;
  bool _procesando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargarMedios();
  }

  @override
  void dispose() {
    _recibidoController.dispose();
    _ventas.close();
    super.dispose();
  }

  Future<void> _cargarMedios() async {
    setState(() {
      _cargandoMedios = true;
      _error = null;
    });
    try {
      final recibidos = await _ventas.obtenerMediosPago();
      const locales = {
        'cash': 'efectivo',
        'card': 'tarjeta',
        'qr': 'billetera_digital',
      };
      final disponibles = recibidos
          .where(
            (medio) =>
                ConfiguracionService.metodosPago.value[locales[medio.id]] ??
                false,
          )
          .toList();
      if (!mounted) return;
      setState(() {
        _medios = disponibles;
        _medioSeleccionado = disponibles.any((m) => m.id == _medioSeleccionado)
            ? _medioSeleccionado
            : (disponibles.isEmpty ? null : disponibles.first.id);
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _cargandoMedios = false);
    }
  }

  int? get _importeRecibido {
    if (_medioSeleccionado != 'cash') return carritoService.totalCentimos;
    final value = _recibidoController.text.trim().replaceAll(',', '.');
    final amount = double.tryParse(value);
    if (amount == null || !amount.isFinite || amount < 0) return null;
    return (amount * 100).round();
  }

  int? get _vuelto {
    final amount = _importeRecibido;
    if (amount == null || amount < carritoService.totalCentimos) return null;
    return amount - carritoService.totalCentimos;
  }

  Future<void> _confirmar() async {
    if (_medioSeleccionado == null ||
        _procesando ||
        carritoService.items.isEmpty) {
      return;
    }
    final recibido = _importeRecibido;
    if (recibido == null ||
        (_medioSeleccionado == 'cash' &&
            recibido < carritoService.totalCentimos)) {
      setState(() => _error = 'El efectivo recibido debe cubrir el total.');
      return;
    }
    final metodo = _medios.firstWhere((m) => m.id == _medioSeleccionado);
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar cobro'),
        content: Text(
          'Registrar ${_formatear(carritoService.totalCentimos)} con ${metodo.nombre}?'
          '${metodo.simulado ? '\n\nEste pago es una simulación académica.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;
    setState(() {
      _procesando = true;
      _error = null;
    });
    try {
      final result = await _ventas.cobrar(
        items: carritoService.items,
        medioPago: _medioSeleccionado!,
        importeRecibidoCentimos: recibido,
      );
      if (!mounted) return;
      if (!result.aprobada || result.venta == null) {
        setState(
          () => _error = 'El cobro fue rechazado por la simulación. El carrito se conserva; puedes intentarlo otra vez.',
        );
        return;
      }
      final venta = result.venta!;
      carritoService.vaciarCarrito();
      if (centralSyncEnabled) {
        unawaited(SincronizacionVentasService.instance.actualizarEstado());
        unawaited(SincronizacionVentasService.instance.sincronizarAhora());
      }
      Navigator.pop(context, venta);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  String _formatear(int centimos) =>
      'S/ ${(centimos / 100).toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Procesar cobro')),
      body: AnimatedBuilder(
        animation: carritoService,
        builder: (context, _) => SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Revisa el pedido',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              ...carritoService.items.map(
                (item) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.producto.nombreCompleto),
                  subtitle: Text(
                    '${item.cantidad} × ${item.producto.precioFormateado}',
                  ),
                  trailing: Text(_formatear(item.subtotalCentimos)),
                ),
              ),
              const Divider(height: 28),
              _linea('Subtotal', carritoService.totalCentimos),
              _linea('Total', carritoService.totalCentimos, destacado: true),
              const SizedBox(height: 24),
              Text(
                'Medio de pago',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (_cargandoMedios)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null && _medios.isEmpty)
                OutlinedButton.icon(
                  onPressed: _cargarMedios,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar conexión'),
                )
              else if (_medios.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No hay medios activos. Revisa Ajustes o la conexión con la API.',
                  ),
                )
              else ...[
                IgnorePointer(
                  ignoring: _procesando,
                  child: RadioGroup<String>(
                    groupValue: _medioSeleccionado,
                    onChanged: (value) =>
                        setState(() => _medioSeleccionado = value),
                    child: Column(
                      children: [
                        for (final medio in _medios)
                          RadioListTile<String>(
                            value: medio.id,
                            title: Text(medio.nombre),
                            subtitle: medio.simulado
                                ? const Text(
                                    'Simulación académica; no es un pago real',
                                  )
                                : null,
                          ),
                      ],
                    ),
                  ),
                ),
                if (_medioSeleccionado == 'cash') ...[
                  TextField(
                    controller: _recibidoController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*[.,]?\d{0,2}'),
                      ),
                    ],
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Efectivo recibido',
                      prefixText: 'S/ ',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Vuelto: ${_vuelto == null ? '—' : _formatear(_vuelto!)}',
                  ),
                ],
              ],
              if (_error != null && _medios.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: colors.error)),
              ],
              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: _procesando || _cargandoMedios || _medios.isEmpty
                    ? null
                    : _confirmar,
                icon: _procesando
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.lock_outline),
                label: Text(_procesando ? 'Procesando...' : 'Confirmar cobro'),
              ),
              if (_error != null && _medios.isNotEmpty)
                TextButton.icon(
                  onPressed: _procesando ? null : _confirmar,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              const SizedBox(height: 10),
              Text(
                'El registro local se guarda solo tras una aprobación de la API.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _linea(String label, int cents, {bool destacado = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Text(
          label,
          style: destacado
              ? const TextStyle(fontWeight: FontWeight.bold)
              : null,
        ),
        const Spacer(),
        Text(
          _formatear(cents),
          style: destacado
              ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 20)
              : null,
        ),
      ],
    ),
  );
}

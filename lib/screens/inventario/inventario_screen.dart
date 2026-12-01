import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/movimiento_inventario.dart';
import '../../models/producto.dart';
import '../../services/catalogo_service.dart';
import '../../services/central_api_service.dart';
import '../../services/inventario_service.dart';
import '../../services/ventas_service.dart';
import '../../services/sincronizacion_ventas_service.dart';

enum FiltroStock { todos, agotados, pocasExistencias }

enum TipoAccionStock { entrada, salida, ajuste }

class InventarioScreen extends StatefulWidget {
  const InventarioScreen({super.key});

  @override
  State<InventarioScreen> createState() => _InventarioScreenState();
}

class _InventarioScreenState extends State<InventarioScreen> {
  final _service = InventarioService();
  final _busqueda = TextEditingController();
  List<Producto> _productos = [];
  List<Map<String, dynamic>> _conflictos = [];
  bool _cargando = true;
  String? _error;
  FiltroStock _filtro = FiltroStock.todos;
  bool _esAdmin = false;
  bool _sincronizando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
    if (centralSyncEnabled) _cargarPermisos();
  }

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    if (!mounted) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final productos = await _service.obtenerProductos(
        busqueda: _busqueda.text,
      );
      List<Map<String, dynamic>> conflicts = _conflictos;
      if (centralSyncEnabled) {
        try {
          conflicts = await CentralApiService.instance
              .obtenerConflictosInventario();
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _productos = productos;
          _conflictos = conflicts;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = centralSyncEnabled
              ? 'No se pudo consultar el inventario central. Revisa la conexión con el servidor.'
              : 'No se pudo consultar SQLite.',
        );
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _cargarPermisos() async {
    try {
      final session = await CentralApiService.instance.obtenerSesion();
      if (mounted) setState(() => _esAdmin = session['isAdmin'] == true);
    } catch (_) {
      if (mounted) setState(() => _esAdmin = false);
    }
  }

  Future<void> _sincronizarCentral() async {
    if (!centralSyncEnabled || !_esAdmin || _sincronizando) return;
    setState(() => _sincronizando = true);
    final sales = VentasService();
    try {
      final products = await CatalogoService.obtenerProductosLocales(
        incluirInactivos: true,
      );
      await CentralApiService.instance.sincronizarCatalogo(products);
      final (imported, skipped) = await sales.importarHistorialLocalCentral();
      await _cargar();
      if (mounted) {
        _mensaje(
          'Catálogo sincronizado. Ventas históricas importadas: $imported; ya existentes: $skipped.',
        );
      }
    } catch (error) {
      if (mounted) _mensaje(error.toString(), error: true);
    } finally {
      sales.close();
      if (mounted) setState(() => _sincronizando = false);
    }
  }

  Future<void> _marcarConflictoRevisado(Map<String, dynamic> conflicto) async {
    if (!_esAdmin) return;
    try {
      await CentralApiService.instance.resolverConflictoInventario(
        conflicto['id'],
      );
      await SincronizacionVentasService.instance.actualizarEstado();
      await _cargar();
    } catch (error) {
      if (mounted) _mensaje(error.toString(), error: true);
    }
  }

  List<Producto> get _filtrados => switch (_filtro) {
    FiltroStock.todos => _productos,
    FiltroStock.agotados => _productos.where((p) => p.agotado).toList(),
    FiltroStock.pocasExistencias =>
      _productos.where((p) => p.pocasExistencias).toList(),
  };

  Future<void> _inicializarStockDemo() async {
    if (centralSyncEnabled && !_esAdmin) return;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Inicializar stock de demostración'),
        content: Text(
          centralSyncEnabled
              ? 'Enviará la solicitud al inventario central. Solo se asignará stock a productos demo sin stock ni movimientos previos. Esta operación no se puede repetir.'
              : 'Asignará stock ficticio solo a productos demo en cero y sin movimientos. No cambia ventas ni existencias ya registradas. Esta operación puede repetirse sin duplicar movimientos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Inicializar'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;
    try {
      final resultado = await _service.inicializarStockDemostracion();
      await _cargar();
      if (!mounted) return;
      _mensaje(
        resultado.yaInicializado
            ? 'El stock demo central ya estaba inicializado; no se hicieron cambios.'
            : 'Inicialización ${centralSyncEnabled ? 'central' : 'local'} completada: '
                  '${resultado.inicializados} productos, '
                  '${resultado.movimientosCreados} movimientos ficticios.',
      );
    } catch (error) {
      if (mounted) _mensaje(error.toString(), error: true);
    }
  }

  Future<void> _movimiento(Producto producto, TipoAccionStock tipo) async {
    final request = await showDialog<_SolicitudStock>(
      context: context,
      builder: (_) => _DialogoMovimiento(producto: producto, tipo: tipo),
    );
    if (request == null) return;
    try {
      switch (tipo) {
        case TipoAccionStock.entrada:
          await _service.registrarEntrada(
            productoId: producto.id,
            cantidad: request.cantidad,
            motivo: request.motivo,
          );
        case TipoAccionStock.salida:
          await _service.registrarSalida(
            productoId: producto.id,
            cantidad: request.cantidad,
            motivo: request.motivo,
          );
        case TipoAccionStock.ajuste:
          await _service.ajustarStock(
            productoId: producto.id,
            nuevoStock: request.cantidad,
            motivo: request.motivo,
          );
      }
      await _cargar();
      if (mounted) _mensaje('Inventario actualizado.');
    } catch (error) {
      if (mounted) _mensaje(error.toString(), error: true);
    }
  }

  Future<void> _editarMinimo(Producto producto) async {
    final value = await showDialog<int>(
      context: context,
      builder: (_) => _DialogoStockMinimo(producto: producto),
    );
    if (value == null) return;
    try {
      await _service.actualizarStockMinimo(producto.id, value);
      await _cargar();
    } catch (error) {
      if (mounted) _mensaje(error.toString(), error: true);
    }
  }

  Future<void> _historial(Producto producto) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HistorialMovimientosScreen(producto: producto),
      ),
    );
  }

  void _mensaje(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventario'),
        actions: [
          if (centralSyncEnabled && _esAdmin)
            IconButton(
              tooltip: 'Sincronizar catálogo e historial local',
              onPressed: _sincronizando ? null : _sincronizarCentral,
              icon: _sincronizando
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_sync_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _busqueda,
              onChanged: (_) => _cargar(),
              decoration: const InputDecoration(
                labelText: 'Buscar producto',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
          ),
          SizedBox(
            height: 52,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              scrollDirection: Axis.horizontal,
              children: [
                _filtroChip('Todos', FiltroStock.todos),
                _filtroChip('Agotados', FiltroStock.agotados),
                _filtroChip('Pocas existencias', FiltroStock.pocasExistencias),
              ],
            ),
          ),
          if (centralSyncEnabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_done_outlined,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _esAdmin ? 'Inventario central · administrador' : 'Inventario central · consulta; los cambios requieren administrador',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          if (!centralSyncEnabled || _esAdmin)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: _inicializarStockDemo,
                  icon: Icon(
                    centralSyncEnabled
                        ? Icons.cloud_upload_outlined
                        : Icons.inventory_2_outlined,
                  ),
                  label: Text(
                    centralSyncEnabled
                        ? 'Inicializar stock demo central'
                        : 'Preparar stock demo local',
                  ),
                ),
              ),
            ),
          if (centralSyncEnabled && _conflictos.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 210),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _conflictos.length,
                itemBuilder: (context, index) {
                  final conflict = _conflictos[index];
                  return Card(
                    margin: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                    color: colors.errorContainer,
                    child: ListTile(
                      leading: const Icon(Icons.warning_amber_rounded),
                      title: Text(
                        'Diferencia de stock: ${conflict['productName']}',
                      ),
                      subtitle: Text(
                        'Venta ${conflict['saleId']} · faltaron ${conflict['shortageQuantity']} unidad(es). Ajusta el inventario y luego marca revisado.',
                      ),
                      trailing: _esAdmin
                          ? IconButton(
                              tooltip: 'Marcar revisado',
                              onPressed: () =>
                                  _marcarConflictoRevisado(conflict),
                              icon: const Icon(Icons.check_circle_outline),
                            )
                          : null,
                    ),
                  );
                },
              ),
            ),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        TextButton.icon(
                          onPressed: _cargar,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  )
                : _filtrados.isEmpty
                ? const Center(
                    child: Text('No hay productos para este filtro.'),
                  )
                : RefreshIndicator(
                    onRefresh: _cargar,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                      itemCount: _filtrados.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final product = _filtrados[index];
                        final badgeColor = product.agotado
                            ? colors.errorContainer
                            : product.pocasExistencias
                            ? colors.tertiaryContainer
                            : colors.primaryContainer;
                        final badgeText = product.agotado
                            ? 'Agotado'
                            : product.pocasExistencias
                            ? 'Pocas existencias'
                            : 'Disponible';
                        return Card(
                          color: colors.surfaceContainerLow,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        product.nombreCompleto,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                            ),
                                      ),
                                    ),
                                    if (!centralSyncEnabled || _esAdmin)
                                      PopupMenuButton<TipoAccionStock>(
                                        tooltip: 'Movimiento de stock',
                                        onSelected: (value) =>
                                            _movimiento(product, value),
                                        itemBuilder: (_) => const [
                                          PopupMenuItem(
                                            value: TipoAccionStock.entrada,
                                            child: Text(
                                              'Entrada de mercadería',
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: TipoAccionStock.salida,
                                            child: Text('Salida justificada'),
                                          ),
                                          PopupMenuItem(
                                            value: TipoAccionStock.ajuste,
                                            child: Text('Ajustar existencias'),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                                Text(
                                  '${product.categoria} · ${product.activo ? 'Activo' : 'Inactivo'}',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Chip(
                                      label: Text(
                                        'Stock: ${product.stockActual}',
                                      ),
                                    ),
                                    Chip(
                                      label: Text(
                                        'Mínimo: ${product.stockMinimo}',
                                      ),
                                    ),
                                    Chip(
                                      backgroundColor: badgeColor,
                                      label: Text(badgeText),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    if (!centralSyncEnabled || _esAdmin)
                                      TextButton.icon(
                                        onPressed: () => _editarMinimo(product),
                                        icon: const Icon(Icons.tune),
                                        label: const Text('Mínimo'),
                                      ),
                                    const Spacer(),
                                    TextButton.icon(
                                      onPressed: () => _historial(product),
                                      icon: const Icon(Icons.history),
                                      label: const Text('Movimientos'),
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
          ),
        ],
      ),
    );
  }

  Widget _filtroChip(String label, FiltroStock value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: ChoiceChip(
      label: Text(label),
      selected: _filtro == value,
      onSelected: (_) => setState(() => _filtro = value),
    ),
  );
}

class _SolicitudStock {
  final int cantidad;
  final String motivo;
  const _SolicitudStock(this.cantidad, this.motivo);
}

class _DialogoStockMinimo extends StatefulWidget {
  const _DialogoStockMinimo({required this.producto});

  final Producto producto;

  @override
  State<_DialogoStockMinimo> createState() => _DialogoStockMinimoState();
}

class _DialogoStockMinimoState extends State<_DialogoStockMinimo> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.producto.stockMinimo}',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Stock mínimo'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: widget.producto.nombreCompleto,
        helperText: 'Alerta cuando el stock quede entre 1 y este mínimo.',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, int.tryParse(_controller.text)),
        child: const Text('Guardar'),
      ),
    ],
  );
}

class _DialogoMovimiento extends StatefulWidget {
  final Producto producto;
  final TipoAccionStock tipo;
  const _DialogoMovimiento({required this.producto, required this.tipo});
  @override
  State<_DialogoMovimiento> createState() => _DialogoMovimientoState();
}

class _DialogoMovimientoState extends State<_DialogoMovimiento> {
  late final TextEditingController _cantidad = TextEditingController(
    text: widget.tipo == TipoAccionStock.ajuste
        ? '${widget.producto.stockActual}'
        : '',
  );
  final TextEditingController _motivo = TextEditingController();

  @override
  void dispose() {
    _cantidad.dispose();
    _motivo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (widget.tipo) {
      TipoAccionStock.entrada => 'Entrada de mercadería',
      TipoAccionStock.salida => 'Salida de inventario',
      TipoAccionStock.ajuste => 'Ajuste de inventario',
    };
    return AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.producto.nombreCompleto),
          const SizedBox(height: 12),
          TextField(
            controller: _cantidad,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: widget.tipo == TipoAccionStock.ajuste
                  ? 'Nuevo stock'
                  : 'Cantidad',
            ),
          ),
          if (widget.tipo != TipoAccionStock.entrada) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _motivo,
              maxLength: 140,
              decoration: const InputDecoration(
                labelText: 'Motivo u observación *',
              ),
            ),
          ],
          if (widget.tipo == TipoAccionStock.entrada)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'La cantidad agregada se registrará como movimiento de entrada.',
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final cantidad = int.tryParse(_cantidad.text);
            if (cantidad == null || cantidad <= 0) {
              return;
            }
            if (widget.tipo != TipoAccionStock.entrada &&
                _motivo.text.trim().isEmpty) {
              return;
            }
            Navigator.pop(
              context,
              _SolicitudStock(cantidad, _motivo.text.trim()),
            );
          },
          child: const Text('Registrar'),
        ),
      ],
    );
  }
}

class HistorialMovimientosScreen extends StatefulWidget {
  final Producto producto;
  const HistorialMovimientosScreen({super.key, required this.producto});
  @override
  State<HistorialMovimientosScreen> createState() =>
      _HistorialMovimientosScreenState();
}

class _HistorialMovimientosScreenState
    extends State<HistorialMovimientosScreen> {
  final _service = InventarioService();
  late Future<List<MovimientoInventario>> _future;
  @override
  void initState() {
    super.initState();
    _future = _service.obtenerMovimientos(widget.producto.id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Movimientos de stock')),
    body: FutureBuilder<List<MovimientoInventario>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return const Center(
            child: Text('No se pudo abrir el historial de inventario.'),
          );
        }
        final movimientos = snapshot.data ?? [];
        if (movimientos.isEmpty) {
          return const Center(
            child: Text('Este producto todavía no tiene movimientos.'),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: movimientos.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final movimiento = movimientos[index];
            final demoLabel = movimiento.esDemo ? ' · DEMOSTRACIÓN' : '';
            return ListTile(
              leading: Icon(_iconoMovimiento(movimiento.tipo)),
              title: Text(
                '${_nombreMovimiento(movimiento.tipo)} · ${movimiento.cantidad}$demoLabel',
              ),
              subtitle: Text(
                '${movimiento.stockAnterior} → ${movimiento.stockResultante}\n${movimiento.fecha.toLocal()} · ${movimiento.usuarioNombre}\n${movimiento.motivo}',
              ),
              isThreeLine: true,
            );
          },
        );
      },
    ),
  );

  IconData _iconoMovimiento(String tipo) => switch (tipo) {
    'entrada' => Icons.add_box_outlined,
    'salida_manual' => Icons.remove_circle_outline,
    'salida_venta' => Icons.point_of_sale_outlined,
    _ => Icons.tune,
  };
  String _nombreMovimiento(String tipo) => switch (tipo) {
    'entrada' => 'Entrada',
    'salida_manual' => 'Salida manual',
    'salida_venta' => 'Salida por venta',
    _ => 'Ajuste',
  };
}

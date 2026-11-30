import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../models/item_compra.dart';
import '../models/venta.dart';
import 'central_api_service.dart';
import 'database_service.dart';

const paymentsApiUrl = String.fromEnvironment(
  'PAYMENTS_API_URL',
  defaultValue: 'http://10.0.2.2:3000',
);
const storeDisplayName = String.fromEnvironment(
  'STORE_NAME',
  defaultValue: 'Caja inteligente',
);

class MedioPagoApi {
  final String id;
  final String nombre;
  final bool simulado;

  const MedioPagoApi(this.id, this.nombre, this.simulado);

  factory MedioPagoApi.fromJson(Map<String, dynamic> json) => MedioPagoApi(
    json['id'] as String,
    json['name'] as String,
    json['simulated'] as bool,
  );
}

class CajeroSesion {
  final String uid;
  final String nombre;
  final String token;
  const CajeroSesion({
    required this.uid,
    required this.nombre,
    required this.token,
  });
}

class RespuestaCobro {
  final String operacionId;
  final String estado;
  final String medioPago;
  final int totalCentimos;
  final int importeRecibidoCentimos;
  final int vueltoCentimos;
  final String cajeroUid;
  final DateTime fecha;
  final bool simulado;
  final bool duplicado;
  final bool centralizada;
  final List<ActualizacionStock> stockUpdates;

  const RespuestaCobro({
    required this.operacionId,
    required this.estado,
    required this.medioPago,
    required this.totalCentimos,
    required this.importeRecibidoCentimos,
    required this.vueltoCentimos,
    required this.cajeroUid,
    required this.fecha,
    required this.simulado,
    required this.duplicado,
    this.centralizada = false,
    this.stockUpdates = const [],
  });

  factory RespuestaCobro.fromJson(Map<String, dynamic> json) {
    final data = json['data'] as Map<String, dynamic>;
    return RespuestaCobro(
      operacionId: data['operationId'] as String,
      estado: data['status'] as String,
      medioPago: data['method'] as String,
      totalCentimos: (data['totalCents'] as num).toInt(),
      importeRecibidoCentimos: (data['amountReceivedCents'] as num).toInt(),
      vueltoCentimos: (data['changeCents'] as num).toInt(),
      cajeroUid: data['cashierUid'] as String,
      fecha: DateTime.parse(data['createdAt'] as String),
      simulado: data['simulated'] as bool,
      duplicado: json['duplicate'] == true,
      centralizada: data['centralized'] == true,
      stockUpdates: (data['stockUpdates'] as List<dynamic>? ?? const [])
          .map(
            (raw) => ActualizacionStock.fromJson(raw as Map<String, dynamic>),
          )
          .toList(),
    );
  }
}

class ActualizacionStock {
  final String productId;
  final int stock;
  const ActualizacionStock(this.productId, this.stock);
  factory ActualizacionStock.fromJson(Map<String, dynamic> json) =>
      ActualizacionStock(
        json['productId'] as String,
        (json['stock'] as num).toInt(),
      );
}

class VentaResultado {
  final RespuestaCobro cobro;
  final Venta? venta;

  const VentaResultado({required this.cobro, this.venta});
  bool get aprobada => cobro.estado == 'approved';
}

class VentasException implements Exception {
  final String message;
  const VentasException(this.message);
  @override
  String toString() => message;
}

class VentasService {
  VentasService({
    http.Client? client,
    FirebaseAuth? auth,
    String? baseUrl,
    Future<CajeroSesion?> Function()? cashierProvider,
    Future<Venta> Function(List<ItemCompra>, RespuestaCobro, CajeroSesion)?
    persistor,
  }) : _client = client ?? http.Client(),
       // ignore: prefer_initializing_formals
       _auth = auth,
       _baseUrl = (baseUrl ?? paymentsApiUrl).replaceFirst(RegExp(r'/$'), ''),
       // ignore: prefer_initializing_formals
       _cashierProvider = cashierProvider,
       // ignore: prefer_initializing_formals
       _persistor = persistor;

  final http.Client _client;
  final FirebaseAuth? _auth;
  final String _baseUrl;
  final Future<CajeroSesion?> Function()? _cashierProvider;
  final Future<Venta> Function(List<ItemCompra>, RespuestaCobro, CajeroSesion)?
  _persistor;
  String? _clavePendiente;
  String? _huellaPendiente;

  static int subtotalCentimos(Iterable<ItemCompra> items) => items.fold(
    0,
    (suma, item) => suma + item.producto.precioCentimos * item.cantidad,
  );

  static int vueltoCentimos(int recibidoCentimos, int totalCentimos) {
    if (recibidoCentimos < totalCentimos) {
      throw const VentasException('El importe recibido no cubre el total.');
    }
    return recibidoCentimos - totalCentimos;
  }

  Future<List<MedioPagoApi>> obtenerMediosPago() async {
    final response = await _request('GET', '/api/payment-methods');
    final body = _decode(response);
    if (response.statusCode != 200 || body['ok'] != true) {
      throw VentasException(
        _mensajeApi(body, 'No se pudieron consultar los medios de pago.'),
      );
    }
    final data = body['data'] as List<dynamic>;
    return data
        .map((item) => MedioPagoApi.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<VentaResultado> cobrar({
    required List<ItemCompra> items,
    required String medioPago,
    required int importeRecibidoCentimos,
  }) async {
    final usuario = await (_cashierProvider ?? _cajeroFirebase)();
    if (usuario == null) {
      throw const VentasException(
        'La sesión del cajero expiró. Inicia sesión nuevamente.',
      );
    }
    if (items.isEmpty) {
      throw const VentasException('El carrito está vacío.');
    }
    final total = subtotalCentimos(items);
    if (total <= 0 || total > 1000000000) {
      throw const VentasException('El total no es válido.');
    }
    if (medioPago == 'cash') vueltoCentimos(importeRecibidoCentimos, total);
    final lineas = items
        .map(
          (item) => {
            'productId': item.producto.id,
            'name': item.producto.nombreCompleto,
            'quantity': item.cantidad,
            'unitPriceCents': item.producto.precioCentimos,
          },
        )
        .toList();
    final huella = jsonEncode({
      'items': lineas,
      'method': medioPago,
      'received': importeRecibidoCentimos,
    });
    if (_huellaPendiente != huella || _clavePendiente == null) {
      _huellaPendiente = huella;
      _clavePendiente = _nuevaClaveIdempotencia();
    }
    final token = usuario.token;
    if (token.isEmpty) {
      throw const VentasException(
        'No se pudo validar la sesión con el servidor.',
      );
    }
    final response = await _request(
      'POST',
      '/api/charges',
      token: token,
      idempotencyKey: _clavePendiente,
      body: {
        'method': medioPago,
        'amountReceivedCents': importeRecibidoCentimos,
        'items': lineas,
      },
    );
    final body = _decode(response);
    if (response.statusCode != 200 || body['ok'] != true) {
      throw VentasException(
        _mensajeApi(
          body,
          'La API no pudo procesar el cobro. Puedes reintentar.',
        ),
      );
    }
    final result = RespuestaCobro.fromJson(body);
    if (result.estado != 'approved' && result.estado != 'rejected') {
      throw const VentasException(
        'La API devolvió un estado de cobro inválido.',
      );
    }
    if (result.totalCentimos != total || result.cajeroUid != usuario.uid) {
      throw const VentasException(
        'La respuesta de cobro no coincide con el carrito o la sesión.',
      );
    }
    if (result.estado == 'rejected') {
      _clavePendiente = null;
      _huellaPendiente = null;
      return VentaResultado(cobro: result);
    }

    final venta = await (_persistor ?? _guardarVentaAprobada)(
      items,
      result,
      usuario,
    );
    _clavePendiente = null;
    _huellaPendiente = null;
    return VentaResultado(cobro: result, venta: venta);
  }

  Future<http.Response> _request(
    String method,
    String route, {
    String? token,
    String? idempotencyKey,
    Map<String, Object?>? body,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl$route');
      final headers = <String, String>{'accept': 'application/json'};
      if (body != null) {
        headers['content-type'] = 'application/json';
      }
      if (token != null) {
        headers['authorization'] = 'Bearer $token';
      }
      if (idempotencyKey != null) {
        headers['idempotency-key'] = idempotencyKey;
      }
      return method == 'GET'
          ? await _client
                .get(uri, headers: headers)
                .timeout(const Duration(seconds: 12))
          : await _client
                .post(uri, headers: headers, body: jsonEncode(body))
                .timeout(const Duration(seconds: 20));
    } catch (error) {
      throw const VentasException(
        'No se pudo conectar con la API de cobros. Revisa la conexión e inténtalo otra vez.',
      );
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {}
    throw const VentasException('La API devolvió una respuesta inválida.');
  }

  String _mensajeApi(Map<String, dynamic> body, String fallback) {
    final error = body['error'];
    if (error is Map<String, dynamic> && error['message'] is String) {
      return error['message'] as String;
    }
    return fallback;
  }

  String _nuevaClaveIdempotencia() {
    final random = Random.secure();
    final chars = List.generate(
      32,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    return '${DateTime.now().microsecondsSinceEpoch}-$chars';
  }

  Future<CajeroSesion?> _cajeroFirebase() async {
    final user = (_auth ?? FirebaseAuth.instance).currentUser;
    if (user == null) {
      return null;
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      return null;
    }
    return CajeroSesion(
      uid: user.uid,
      nombre: user.displayName ?? user.email ?? user.uid,
      token: token,
    );
  }

  Future<Venta> _guardarVentaAprobada(
    List<ItemCompra> items,
    RespuestaCobro pago,
    CajeroSesion usuario,
  ) async {
    final db = await DatabaseService.instance.database;
    return db.transaction((txn) async {
      final existente = await txn.query(
        'ventas',
        where: 'id = ?',
        whereArgs: [pago.operacionId],
        limit: 1,
      );
      if (existente.isNotEmpty) {
        final detalles = await txn.query(
          'detalles_venta',
          where: 'venta_id = ?',
          whereArgs: [pago.operacionId],
        );
        return Venta.fromMap(
          existente.first,
          detalles: detalles.map(DetalleVenta.fromMap).toList(),
        );
      }
      final cantidadesPorProducto = <String, int>{};
      for (final item in items) {
        cantidadesPorProducto.update(
          item.producto.id,
          (cantidad) => cantidad + item.cantidad,
          ifAbsent: () => item.cantidad,
        );
      }
      final stockAntes = <String, int>{};
      final faltantes = <String>[];
      if (!pago.centralizada) {
        for (final entrada in cantidadesPorProducto.entries) {
          final filasProducto = await txn.query(
            'productos',
            columns: ['nombre', 'stock_actual', 'activo'],
            where: 'id = ?',
            whereArgs: [entrada.key],
            limit: 1,
          );
          if (filasProducto.isEmpty ||
              (filasProducto.single['activo'] as num).toInt() != 1) {
            faltantes.add('Producto ${entrada.key} ya no está activo');
            continue;
          }
          final row = filasProducto.single;
          final disponibles = (row['stock_actual'] as num).toInt();
          stockAntes[entrada.key] = disponibles;
          if (disponibles < entrada.value) {
            faltantes.add(
              '${row['nombre']}: disponibles $disponibles, solicitadas ${entrada.value}',
            );
          }
        }
      }
      if (faltantes.isNotEmpty) {
        throw VentasException(
          'Stock insuficiente para completar la venta. ${faltantes.join('; ')}. Corrige el carrito o registra una entrada de mercadería.',
        );
      }
      final detalles = items
          .map(
            (item) => DetalleVenta(
              productoId: item.producto.id,
              nombre: item.producto.nombre,
              marca: item.producto.marca,
              presentacion: item.producto.presentacion,
              categoria: item.producto.categoria,
              cantidad: item.cantidad,
              precioUnitarioCentimos: item.producto.precioCentimos,
              subtotalCentimos: item.subtotalCentimos,
            ),
          )
          .toList();
      final subtotal = detalles.fold<int>(
        0,
        (suma, detalle) => suma + detalle.subtotalCentimos,
      );
      if (subtotal != pago.totalCentimos) {
        throw const VentasException('El total cambió durante el cobro.');
      }
      final venta = Venta(
        id: pago.operacionId,
        fecha: pago.fecha,
        cajeroUid: usuario.uid,
        cajeroNombre: usuario.nombre,
        subtotalCentimos: subtotal,
        totalCentimos: pago.totalCentimos,
        estado: 'approved',
        medioPago: pago.medioPago,
        importeRecibidoCentimos: pago.importeRecibidoCentimos,
        vueltoCentimos: pago.vueltoCentimos,
        estadoPago: 'approved',
        detalles: detalles,
      );
      await txn.insert('ventas', {
        'id': venta.id,
        'fecha': venta.fecha.toIso8601String(),
        'cajero_uid': venta.cajeroUid,
        'cajero_nombre': venta.cajeroNombre,
        'subtotal_centimos': venta.subtotalCentimos,
        'total_centimos': venta.totalCentimos,
        'estado': venta.estado,
        'medio_pago': venta.medioPago,
        'importe_recibido_centimos': venta.importeRecibidoCentimos,
        'vuelto_centimos': venta.vueltoCentimos,
        'estado_pago': venta.estadoPago,
      });
      for (final detalle in detalles) {
        await txn.insert('detalles_venta', detalle.toMap(venta.id));
      }
      await txn.insert('pagos', {
        'id': pago.operacionId,
        'venta_id': venta.id,
        'operacion_id': pago.operacionId,
        'medio_pago': pago.medioPago,
        'importe_recibido_centimos': pago.importeRecibidoCentimos,
        'vuelto_centimos': pago.vueltoCentimos,
        'estado': pago.estado,
        'fecha': pago.fecha.toIso8601String(),
      });
      if (pago.centralizada) {
        for (final update in pago.stockUpdates) {
          await txn.update(
            'productos',
            {'stock_actual': update.stock},
            where: 'id = ?',
            whereArgs: [update.productId],
          );
        }
      } else {
        for (final entrada in cantidadesPorProducto.entries) {
          final anterior = stockAntes[entrada.key]!;
          final resultante = anterior - entrada.value;
          final actualizados = await txn.rawUpdate(
            '''UPDATE productos
             SET stock_actual = stock_actual - ?
             WHERE id = ? AND activo = 1 AND stock_actual >= ?''',
            [entrada.value, entrada.key, entrada.value],
          );
          if (actualizados != 1) {
            throw const VentasException(
              'El stock cambió durante la operación; vuelve a revisar el carrito.',
            );
          }
          await txn.insert('movimientos_inventario', {
            'producto_id': entrada.key,
            'tipo': 'salida_venta',
            'cantidad': entrada.value,
            'stock_anterior': anterior,
            'stock_resultante': resultante,
            'fecha': pago.fecha.toIso8601String(),
            'usuario_uid': usuario.uid,
            'usuario_nombre': usuario.nombre,
            'motivo': 'Venta ${pago.operacionId}',
            'es_demo': 0,
          });
        }
      }
      return venta;
    });
  }

  Future<List<Venta>> obtenerHistorial({
    DateTime? desde,
    DateTime? hasta,
    String? estado,
  }) async {
    if (centralSyncEnabled) {
      return CentralApiService.instance.obtenerVentas(
        desde: desde,
        hasta: hasta,
      );
    }
    return obtenerHistorialLocal(desde: desde, hasta: hasta, estado: estado);
  }

  Future<List<Venta>> obtenerHistorialLocal({
    DateTime? desde,
    DateTime? hasta,
    String? estado,
  }) async {
    final db = await DatabaseService.instance.database;
    final where = <String>[];
    final args = <Object?>[];
    if (desde != null) {
      where.add('fecha >= ?');
      args.add(
        DateTime(desde.year, desde.month, desde.day).toUtc().toIso8601String(),
      );
    }
    if (hasta != null) {
      where.add('fecha < ?');
      args.add(
        DateTime(
          hasta.year,
          hasta.month,
          hasta.day + 1,
        ).toUtc().toIso8601String(),
      );
    }
    if (estado != null && estado != 'Todos') {
      where.add('estado = ?');
      args.add(estado);
    }
    final rows = await db.query(
      'ventas',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'fecha DESC',
    );
    return rows.map((row) => Venta.fromMap(row)).toList();
  }

  Future<Venta?> obtenerVenta(String id) async {
    if (centralSyncEnabled) {
      final ventas = await CentralApiService.instance.obtenerVentas(id: id);
      return ventas.isEmpty ? null : ventas.single;
    }
    return obtenerVentaLocal(id);
  }

  Future<Venta?> obtenerVentaLocal(String id) async {
    final db = await DatabaseService.instance.database;
    final rows = await db.query(
      'ventas',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final details = await db.query(
      'detalles_venta',
      where: 'venta_id = ?',
      whereArgs: [id],
      orderBy: 'id',
    );
    return Venta.fromMap(
      rows.first,
      detalles: details.map(DetalleVenta.fromMap).toList(),
    );
  }

  Future<(int, int)> importarHistorialLocalCentral() async {
    if (!centralSyncEnabled) {
      throw const VentasException(
        'Activa el modo central para importar ventas antiguas.',
      );
    }
    final headers = await obtenerHistorialLocal();
    final fullSales = <Venta>[];
    for (final header in headers) {
      final full = await obtenerVentaLocal(header.id);
      if (full != null && full.detalles.isNotEmpty) fullSales.add(full);
    }
    return CentralApiService.instance.importarVentasLocales(fullSales);
  }

  void close() => _client.close();
}

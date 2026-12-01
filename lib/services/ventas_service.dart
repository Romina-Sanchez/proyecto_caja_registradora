import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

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
  final String? code;
  const VentasException(this.message, {this.code});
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
    bool? centralMode,
  }) : _client = client ?? http.Client(),
       // ignore: prefer_initializing_formals
       _auth = auth,
       _baseUrl = (baseUrl ?? paymentsApiUrl).replaceFirst(RegExp(r'/$'), ''),
       // ignore: prefer_initializing_formals
       _cashierProvider = cashierProvider,
       // ignore: prefer_initializing_formals
       _persistor = persistor,
       _centralMode = centralMode ?? centralSyncEnabled;

  final http.Client _client;
  final FirebaseAuth? _auth;
  final String _baseUrl;
  final Future<CajeroSesion?> Function()? _cashierProvider;
  final Future<Venta> Function(List<ItemCompra>, RespuestaCobro, CajeroSesion)?
  _persistor;
  final bool _centralMode;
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
    return const [MedioPagoApi('cash', 'Efectivo', true),
      MedioPagoApi('card', 'Tarjeta (simulada)', true),
      MedioPagoApi('qr', 'Pago QR (simulado)', true)];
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
            'brand': item.producto.marca,
            'presentation': item.producto.presentacion,
            'category': item.producto.categoria,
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
    await _prepararClavePendiente(huella);
    final deviceId = await obtenerDispositivoId();
    final token = usuario.token;
    late RespuestaCobro result;
    var offline = token.isEmpty;
    if (!offline) {
      try {
        final body = _centralMode
            ? await CentralApiService.instance.cobrar(
                idempotencyKey: _clavePendiente!,
                body: {'method': medioPago, 'amountReceivedCents': importeRecibidoCentimos,
                  'deviceId': deviceId, 'items': lineas})
            : _decode(await _request('POST', '/api/charges', token: token,
                idempotencyKey: _clavePendiente, body: {'method': medioPago,
                  'amountReceivedCents': importeRecibidoCentimos, 'deviceId': deviceId, 'items': lineas}));
        if (!_centralMode && body['ok'] != true) {
          throw VentasException(_mensajeApi(body, 'No se pudo procesar el cobro.'));
        }
        result = RespuestaCobro.fromJson(body);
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
          await _limpiarClavePendiente();
          return VentaResultado(cobro: result);
        }
      } on VentasException catch (error) {
        if (error.code != 'NETWORK_ERROR' && error.code != 'unavailable' && error.code != 'deadline-exceeded') rethrow;
        offline = true;
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR' && error.code != 'unavailable' && error.code != 'deadline-exceeded') {
          throw VentasException(error.message, code: error.code);
        }
        offline = true;
      }
    }
    if (offline) {
      if (medioPago == 'cash' && importeRecibidoCentimos < total) {
        throw const VentasException('El efectivo recibido no cubre el total.');
      }
      final operationId = _clavePendiente;
      if (operationId == null) {
        throw const VentasException(
          'No se pudo crear el identificador de la venta.',
        );
      }
      result = RespuestaCobro(
        operacionId: operationId,
        estado: 'approved',
        medioPago: medioPago,
        totalCentimos: total,
        importeRecibidoCentimos: medioPago == 'cash'
            ? importeRecibidoCentimos
            : total,
        vueltoCentimos: medioPago == 'cash'
            ? importeRecibidoCentimos - total
            : 0,
        cajeroUid: usuario.uid,
        fecha: DateTime.now().toUtc(),
        simulado: true,
        duplicado: false,
      );
    }

    final persistor = _persistor;
    final venta = persistor != null
        ? await persistor(items, result, usuario)
        : await _guardarVentaAprobada(
            items,
            result,
            usuario,
            syncPending: offline && _centralMode,
            deviceId: offline && _centralMode ? deviceId : null,
          );
    await _limpiarClavePendiente();
    return VentaResultado(cobro: result, venta: venta);
  }

  Future<String> obtenerDispositivoId() async {
    const key = 'caja_registradora_device_id_v1';
    try {
      final preferences = await SharedPreferences.getInstance();
      final existing = preferences.getString(key);
      if (existing != null && existing.isNotEmpty) return existing;
      final created = _nuevaClaveIdempotencia();
      await preferences.setString(key, created);
      return created;
    } catch (_) {
      return 'device-${_nuevaClaveIdempotencia()}';
    }
  }

  Future<int> contarVentasPendientes({String? cajeroUid}) async {
    final db = await DatabaseService.instance.database;
    return Sqflite.firstIntValue(
          await db.rawQuery(
            '''SELECT COUNT(*) FROM sincronizacion_ventas s
             JOIN ventas v ON v.id=s.venta_id
             WHERE s.estado='pending'${cajeroUid == null ? '' : ' AND v.cajero_uid=?'}''',
            cajeroUid == null ? null : [cajeroUid],
          ),
        ) ??
        0;
  }

  Future<int> contarConflictosPendientes() async {
    final db = await DatabaseService.instance.database;
    return Sqflite.firstIntValue(
          await db.rawQuery(
            "SELECT COUNT(*) FROM sincronizacion_ventas WHERE estado='conflict'",
          ),
        ) ??
        0;
  }

  Future<int> sincronizarVentasPendientes() async {
    if (!_centralMode) return 0;
    final user = (_auth ?? FirebaseAuth.instance).currentUser;
    if (user == null) return 0;
    final db = await DatabaseService.instance.database;
    final rows = await db.rawQuery(
      '''
      SELECT v.* FROM ventas v
      JOIN sincronizacion_ventas s ON s.venta_id=v.id
      WHERE s.estado='pending' AND v.cajero_uid=?
      ORDER BY v.fecha, v.id LIMIT 50
    ''',
      [user.uid],
    );
    if (rows.isEmpty) return 0;
    final sales = <Venta>[];
    for (final row in rows) {
      final details = await db.query(
        'detalles_venta',
        where: 'venta_id=?',
        whereArgs: [row['id']],
        orderBy: 'id',
      );
      sales.add(
        Venta.fromMap(
          row,
          detalles: details.map(DetalleVenta.fromMap).toList(),
        ),
      );
    }
    try {
      final result = await CentralApiService.instance.sincronizarVentasOffline(
        sales: sales,
        deviceId: await obtenerDispositivoId(),
      );
      final receipts = (result['receipts'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((raw) => Map<String, dynamic>.from(raw))
          .toList();
      final byId = {for (final receipt in receipts) receipt['saleId']: receipt};
      for (final sale in sales) {
        final receipt = byId[sale.id];
        if (receipt == null) continue;
        final conflicts = receipt['conflicts'] as List<dynamic>? ?? const [];
        await db.update(
          'sincronizacion_ventas',
          {
            'estado': conflicts.isEmpty ? 'synced' : 'conflict',
            'intentos':
                Sqflite.firstIntValue(
                  await db.rawQuery(
                    'SELECT intentos FROM sincronizacion_ventas WHERE venta_id=?',
                    [sale.id],
                  ),
                )! +
                1,
            'conflicto_json': conflicts.isEmpty ? null : jsonEncode(conflicts),
            'actualizado_en': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'venta_id=?',
          whereArgs: [sale.id],
        );
      }
      return receipts.length;
    } catch (_) {
      await db.rawUpdate(
        '''
        UPDATE sincronizacion_ventas SET intentos=intentos+1,
          actualizado_en=? WHERE estado='pending' AND venta_id IN
          (SELECT id FROM ventas WHERE cajero_uid=? LIMIT 50)
      ''',
        [DateTime.now().toUtc().toIso8601String(), user.uid],
      );
      rethrow;
    }
  }

  Future<void> _prepararClavePendiente(String huella) async {
    if (_huellaPendiente == huella && _clavePendiente != null) return;
    _huellaPendiente = huella;
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedFingerprint = preferences.getString(
        'pending_charge_fingerprint',
      );
      final savedKey = preferences.getString('pending_charge_key');
      if (savedFingerprint == huella && savedKey != null) {
        _clavePendiente = savedKey;
        return;
      }
      _clavePendiente = _nuevaClaveIdempotencia();
      await preferences.setString('pending_charge_fingerprint', huella);
      await preferences.setString('pending_charge_key', _clavePendiente!);
    } catch (_) {
      _clavePendiente = _nuevaClaveIdempotencia();
    }
  }

  Future<void> _limpiarClavePendiente() async {
    _clavePendiente = null;
    _huellaPendiente = null;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove('pending_charge_fingerprint');
      await preferences.remove('pending_charge_key');
    } catch (_) {}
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
                .timeout(Duration(seconds: route == '/api/charges' ? 6 : 20));
    } catch (error) {
      throw const VentasException(
        'No se pudo conectar con la API de cobros. Revisa la conexión e inténtalo otra vez.',
        code: 'NETWORK_ERROR',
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
    String token = '';
    try {
      token = await user.getIdToken() ?? '';
    } catch (_) {
      // La sesión local identifica al cajero; el token se renueva al sincronizar.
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
    CajeroSesion usuario, {
    bool syncPending = false,
    String? deviceId,
  }) async {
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
      if (syncPending && deviceId != null) {
        await txn.insert('sincronizacion_ventas', {
          'venta_id': venta.id,
          'dispositivo_id': deviceId,
          'estado': 'pending',
          'actualizado_en': DateTime.now().toUtc().toIso8601String(),
        });
      }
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
      try {
        final central = await CentralApiService.instance.obtenerVentas(
          desde: desde,
          hasta: hasta,
        );
        final localPending = await _obtenerVentasLocalesNoSincronizadas(
          desde: desde,
          hasta: hasta,
        );
        final merged = <String, Venta>{
          for (final sale in central) sale.id: sale,
        };
        for (final sale in localPending) {
          merged.putIfAbsent(sale.id, () => sale);
        }
        return merged.values.toList()
          ..sort((a, b) => b.fecha.compareTo(a.fecha));
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR') rethrow;
        return obtenerHistorialLocal(
          desde: desde,
          hasta: hasta,
          estado: estado,
        );
      }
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

  Future<List<Venta>> _obtenerVentasLocalesNoSincronizadas({
    DateTime? desde,
    DateTime? hasta,
  }) async {
    final db = await DatabaseService.instance.database;
    final where = <String>["s.estado IN ('pending','conflict')"];
    final args = <Object?>[];
    if (desde != null) {
      where.add('v.fecha >= ?');
      args.add(
        DateTime(desde.year, desde.month, desde.day).toUtc().toIso8601String(),
      );
    }
    if (hasta != null) {
      where.add('v.fecha < ?');
      args.add(
        DateTime(
          hasta.year,
          hasta.month,
          hasta.day + 1,
        ).toUtc().toIso8601String(),
      );
    }
    final rows = await db.rawQuery('''
      SELECT v.* FROM ventas v JOIN sincronizacion_ventas s ON s.venta_id=v.id
      WHERE ${where.join(' AND ')} ORDER BY v.fecha DESC
    ''', args);
    final sales = <Venta>[];
    for (final row in rows) {
      final details = await db.query(
        'detalles_venta',
        where: 'venta_id=?',
        whereArgs: [row['id']],
        orderBy: 'id',
      );
      sales.add(
        Venta.fromMap(
          row,
          detalles: details.map(DetalleVenta.fromMap).toList(),
        ),
      );
    }
    return sales;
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
    final db = await DatabaseService.instance.database;
    final legacyRows = await db.rawQuery('''
      SELECT v.* FROM ventas v
      LEFT JOIN sincronizacion_ventas s ON s.venta_id=v.id
      WHERE s.venta_id IS NULL ORDER BY v.fecha DESC
    ''');
    final fullSales = <Venta>[];
    for (final row in legacyRows) {
      final details = await db.query(
        'detalles_venta',
        where: 'venta_id=?',
        whereArgs: [row['id']],
        orderBy: 'id',
      );
      if (details.isNotEmpty) {
        fullSales.add(
          Venta.fromMap(
            row,
            detalles: details.map(DetalleVenta.fromMap).toList(),
          ),
        );
      }
    }
    return CentralApiService.instance.importarVentasLocales(fullSales);
  }

  void close() => _client.close();
}

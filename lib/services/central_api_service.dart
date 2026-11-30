import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../models/movimiento_inventario.dart';
import '../models/producto.dart';
import '../models/venta.dart';

const centralSyncEnabled = bool.fromEnvironment(
  'CENTRAL_SYNC_ENABLED',
  defaultValue: false,
);
const centralApiBaseUrl = String.fromEnvironment(
  'CENTRAL_API_URL',
  defaultValue: String.fromEnvironment(
    'PAYMENTS_API_URL',
    defaultValue: 'http://10.0.2.2:3000',
  ),
);

class CentralApiException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  const CentralApiException(this.message, {this.code, this.statusCode});
  @override
  String toString() => message;
}

class SesionCentral {
  final String uid;
  final String nombre;
  final bool esAdministrador;
  const SesionCentral(this.uid, this.nombre, this.esAdministrador);
}

class ResultadoSincronizacion {
  final int insertados;
  final int actualizados;
  final int ventasImportadas;
  final int ventasOmitidas;
  const ResultadoSincronizacion({
    required this.insertados,
    required this.actualizados,
    required this.ventasImportadas,
    required this.ventasOmitidas,
  });
}

class CentralApiService {
  CentralApiService({
    http.Client? client,
    this.auth,
    String? baseUrl,
    bool? enabled,
  }) : _client = client ?? http.Client(),
       _baseUrl = (baseUrl ?? centralApiBaseUrl).replaceFirst(
         RegExp(r'/$'),
         '',
       ),
       enabled = enabled ?? centralSyncEnabled;

  static final CentralApiService instance = CentralApiService();

  final http.Client _client;
  final FirebaseAuth? auth;
  final String _baseUrl;
  final bool enabled;

  Future<Map<String, dynamic>> obtenerSesion() async {
    final body = await _send('GET', '/api/session');
    final data = _data(body);
    return data;
  }

  Future<List<Producto>> obtenerProductos({
    bool incluirInactivos = false,
  }) async {
    final suffix = incluirInactivos ? '?includeInactive=true' : '';
    final body = await _send('GET', '/api/products$suffix');
    return _rows(body).map(productoDesdeJson).toList();
  }

  Future<Producto?> obtenerProducto(String id) async {
    try {
      final body = await _send(
        'GET',
        '/api/products/${Uri.encodeComponent(id)}',
      );
      return productoDesdeJson(_data(body));
    } on CentralApiException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<void> sincronizarCatalogo(List<Producto> products) async {
    await _send(
      'POST',
      '/api/catalog/sync',
      body: {'products': products.map(productoParaApi).toList()},
    );
  }

  Future<Map<String, dynamic>> inicializarInventarioDemo() async {
    final body = await _send('POST', '/api/inventory/demo-initialize', body: const {});
    return _data(body);
  }

  Future<Producto> actualizarProducto(Producto product) async {
    final body = await _send(
      'PATCH',
      '/api/products/${Uri.encodeComponent(product.id)}',
      body: productoParaApi(product),
    );
    return productoDesdeJson(_data(body));
  }

  Future<(Producto, MovimientoInventario)> registrarMovimiento({
    required String productoId,
    required String tipo,
    required int cantidad,
    required String motivo,
    String? requestId,
  }) async {
    final body = await _send(
      'POST',
      '/api/inventory/movements',
      body: {
        'productId': productoId,
        'type': tipo,
        if (tipo == 'adjustment')
          'targetStock': cantidad
        else
          'quantity': cantidad,
        'reason': motivo,
        'requestId': ?requestId,
      },
    );
    final data = _data(body);
    return (
      productoDesdeJson(data['product'] as Map<String, dynamic>),
      movimientoDesdeJson(data['movement'] as Map<String, dynamic>),
    );
  }

  Future<List<MovimientoInventario>> obtenerMovimientos({
    String? productoId,
    DateTime? desde,
    DateTime? hasta,
  }) async {
    final params = <String, String>{};
    if (productoId != null) params['productId'] = productoId;
    if (desde != null) params['from'] = desde.toUtc().toIso8601String();
    if (hasta != null) params['to'] = hasta.toUtc().toIso8601String();
    final uri = Uri(path: '/api/inventory/movements', queryParameters: params);
    final body = await _send('GET', uri.toString());
    return _rows(body).map(movimientoDesdeJson).toList();
  }

  Future<List<Venta>> obtenerVentas({
    DateTime? desde,
    DateTime? hasta,
    String? id,
  }) async {
    final path = id == null
        ? '/api/sales?details=true${_rangoQuery(desde, hasta)}'
        : '/api/sales/${Uri.encodeComponent(id)}';
    final body = await _send('GET', path);
    final rows = id == null ? _rows(body) : [_data(body)];
    return rows.map(ventaDesdeJson).toList();
  }

  Future<Map<String, dynamic>> obtenerResumen({
    DateTime? desde,
    DateTime? hasta,
  }) async {
    final body = await _send(
      'GET',
      '/api/sales/summary${_rangoQuery(desde, hasta)}',
    );
    return _data(body);
  }

  Future<(int, int)> importarVentasLocales(List<Venta> sales) async {
    if (sales.isEmpty) return (0, 0);
    final body = await _send(
      'POST',
      '/api/sales/import-local',
      body: {'sales': sales.map(ventaParaApi).toList()},
    );
    final data = _data(body);
    return (
      (data['imported'] as num).toInt(),
      (data['skipped'] as num).toInt(),
    );
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String route, {
    Map<String, Object?>? body,
  }) async {
    if (!enabled) {
      throw const CentralApiException(
        'Activa CENTRAL_SYNC_ENABLED para usar el inventario compartido.',
        code: 'CENTRAL_MODE_DISABLED',
      );
    }
    final user = (auth ?? FirebaseAuth.instance).currentUser;
    if (user == null) {
      throw const CentralApiException(
        'Inicia sesión para sincronizar con el servidor.',
      );
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw const CentralApiException(
        'No se pudo obtener el token de sesión Firebase.',
      );
    }
    final headers = <String, String>{
      'accept': 'application/json',
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    };
    try {
      final uri = Uri.parse('$_baseUrl$route');
      final response = method == 'GET'
          ? await _client
                .get(uri, headers: headers)
                .timeout(const Duration(seconds: 8))
          : method == 'PATCH'
          ? await _client
                .patch(uri, headers: headers, body: jsonEncode(body))
                .timeout(const Duration(seconds: 12))
          : await _client
                .post(uri, headers: headers, body: jsonEncode(body))
                .timeout(const Duration(seconds: 12));
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const CentralApiException(
          'El servidor central devolvió una respuesta inválida.',
        );
      }
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          decoded['ok'] != true) {
        final error = decoded['error'];
        throw CentralApiException(
          error is Map<String, dynamic> && error['message'] is String
              ? error['message'] as String
              : 'No se pudo completar la operación en el servidor central.',
          code: error is Map<String, dynamic> ? error['code'] as String? : null,
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on CentralApiException {
      rethrow;
    } catch (_) {
      throw const CentralApiException(
        'No se pudo conectar con el servidor central. Verifica que ambos dispositivos estén en la misma red Wi-Fi y que la API esté activa.',
        code: 'NETWORK_ERROR',
      );
    }
  }

  Map<String, dynamic> _data(Map<String, dynamic> response) {
    final value = response['data'];
    if (value is! Map) {
      throw const CentralApiException(
        'El servidor central devolvió un objeto inválido.',
        code: 'INVALID_RESPONSE',
      );
    }
    return Map<String, dynamic>.from(value);
  }

  List<Map<String, dynamic>> _rows(Map<String, dynamic> response) {
    final value = response['data'];
    if (value is! List) {
      throw const CentralApiException(
        'El servidor central devolvió una lista inválida.',
        code: 'INVALID_RESPONSE',
      );
    }
    final rows = <Map<String, dynamic>>[];
    for (final item in value) {
      if (item is! Map) {
        throw const CentralApiException(
          'El servidor central devolvió un elemento inválido.',
          code: 'INVALID_RESPONSE',
        );
      }
      rows.add(Map<String, dynamic>.from(item));
    }
    return rows;
  }

  String _rangoQuery(DateTime? desde, DateTime? hasta) {
    final params = <String, String>{};
    if (desde != null) {
      params['from'] = DateTime(
        desde.year,
        desde.month,
        desde.day,
      ).toUtc().toIso8601String();
    }
    if (hasta != null) {
      params['to'] = DateTime(
        hasta.year,
        hasta.month,
        hasta.day + 1,
      ).toUtc().toIso8601String();
    }
    return params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
  }

  Map<String, Object?> productoParaApi(Producto p) => {
    'id': p.id,
    'name': p.nombre,
    'brand': p.marca,
    'presentation': p.presentacion,
    'category': p.categoria,
    'priceCents': p.precioCentimos,
    'barcode': p.codigoBarras,
    'imagePath': p.imagenPath,
    'active': p.activo,
    'stock': p.stockActual,
    'minimumStock': p.stockMinimo,
    'demo': false,
  };

  Producto productoDesdeJson(Map<String, dynamic> p) => Producto(
    id: p['id'] as String,
    nombre: p['name'] as String,
    marca: p['brand'] as String? ?? '',
    presentacion: p['presentation'] as String? ?? '',
    categoria: p['category'] as String,
    precioCentimos: (p['priceCents'] as num).toInt(),
    codigoBarras: p['barcode'] as String?,
    imagenPath: p['imagePath'] as String?,
    activo: p['active'] == true,
    stockActual: (p['stock'] as num?)?.toInt() ?? 0,
    stockMinimo: (p['minimumStock'] as num?)?.toInt() ?? 0,
  );

  MovimientoInventario movimientoDesdeJson(Map<String, dynamic> m) =>
      MovimientoInventario(
        id: (m['id'] as num?)?.toInt(),
        productoId: m['productId'] as String,
        tipo: switch (m['type']) {
          'entry' => 'entrada',
          'manual_exit' => 'salida_manual',
          'sale_exit' => 'salida_venta',
          _ => 'ajuste',
        },
        cantidad: (m['quantity'] as num).toInt(),
        stockAnterior: (m['stockBefore'] as num).toInt(),
        stockResultante: (m['stockAfter'] as num).toInt(),
        fecha: DateTime.parse(m['createdAt'] as String),
        usuarioUid: m['cashierUid'] as String,
        usuarioNombre: m['cashierName'] as String,
        motivo: m['reason'] as String? ?? '',
        esDemo: m['demo'] == true,
      );

  Venta ventaDesdeJson(Map<String, dynamic> row) {
    final payment = row['payment'] as Map<String, dynamic>? ?? const {};
    final details = (row['details'] as List<dynamic>? ?? const []).map((raw) {
      final d = raw as Map<String, dynamic>;
      return DetalleVenta(
        productoId: d['productId'] as String,
        nombre: d['name'] as String,
        marca: d['brand'] as String? ?? '',
        presentacion: d['presentation'] as String? ?? '',
        categoria: d['category'] as String? ?? '',
        cantidad: (d['quantity'] as num).toInt(),
        precioUnitarioCentimos: (d['unitPriceCents'] as num).toInt(),
        subtotalCentimos: (d['subtotalCents'] as num).toInt(),
      );
    }).toList();
    return Venta(
      id: row['id'] as String,
      fecha: DateTime.parse(row['createdAt'] as String),
      cajeroUid: row['cashierUid'] as String,
      cajeroNombre: row['cashierName'] as String,
      subtotalCentimos: (row['subtotalCents'] as num).toInt(),
      totalCentimos: (row['totalCents'] as num).toInt(),
      estado: row['status'] as String,
      medioPago: row['method'] as String,
      importeRecibidoCentimos: (payment['receivedCents'] as num?)?.toInt() ?? 0,
      vueltoCentimos: (payment['changeCents'] as num?)?.toInt() ?? 0,
      estadoPago: payment['status'] as String? ?? row['status'] as String,
      detalles: details,
    );
  }

  Map<String, Object?> ventaParaApi(Venta sale) => {
    'id': sale.id,
    'operationId': sale.id,
    'cashierUid': sale.cajeroUid,
    'cashierName': sale.cajeroNombre ?? sale.cajeroUid,
    'createdAt': sale.fecha.toUtc().toIso8601String(),
    'subtotalCents': sale.subtotalCentimos,
    'totalCents': sale.totalCentimos,
    'method': sale.medioPago,
    'receivedCents': sale.importeRecibidoCentimos,
    'changeCents': sale.vueltoCentimos,
    'details': sale.detalles
        .map(
          (d) => {
            'productId': d.productoId,
            'name': d.nombre,
            'brand': d.marca,
            'presentation': d.presentacion,
            'category': d.categoria,
            'quantity': d.cantidad,
            'unitPriceCents': d.precioUnitarioCentimos,
            'subtotalCents': d.subtotalCentimos,
          },
        )
        .toList(),
  };

  void close() => _client.close();
}

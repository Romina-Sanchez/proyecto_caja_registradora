import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/movimiento_inventario.dart';
import '../models/producto.dart';
import '../models/venta.dart';
import 'database_service.dart';

const centralSyncEnabled = bool.fromEnvironment(
  'CENTRAL_SYNC_ENABLED',
  defaultValue: true,
);

class CentralApiException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  const CentralApiException(this.message, {this.code, this.statusCode});
  @override
  String toString() => message;
}

/// Acceso al almacén compartido usando únicamente el SDK cliente de Firestore.
/// Las ventas se escriben en transacciones para que el stock nunca sea negativo.
class CentralApiService {
  CentralApiService({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : auth = auth ?? FirebaseAuth.instance,
      firestore = firestore ?? FirebaseFirestore.instance;

  static final CentralApiService instance = CentralApiService();
  final FirebaseAuth auth;
  final FirebaseFirestore firestore;

  CollectionReference<Map<String, dynamic>> get _products =>
      firestore.collection('products');
  CollectionReference<Map<String, dynamic>> get _sales =>
      firestore.collection('sales');
  CollectionReference<Map<String, dynamic>> get _movements =>
      firestore.collection('movements');
  CollectionReference<Map<String, dynamic>> get _conflicts =>
      firestore.collection('inventoryConflicts');

  Future<Map<String, dynamic>> obtenerSesion() async => _guard(() async {
    final uid = _requireAuth();
    final user = auth.currentUser!;
    final role = await firestore.collection('admins').doc(uid).get();
    return {
      'uid': uid,
      'name': user.displayName ?? user.email ?? uid,
      'isAdmin': role.exists,
    };
  });

  Future<List<Producto>> obtenerProductos({
    bool incluirInactivos = false,
  }) async => _guard(() async {
    _requireAuth();
    final snap = await _products.get();
    return snap.docs
        .where((d) => incluirInactivos || d.data()['active'] == true)
        .map((d) => productoDesdeJson({'id': d.id, ...d.data()}))
        .toList();
  });

  Future<Producto?> obtenerProducto(String id) async => _guard(() async {
    _requireAuth();
    final d = await _products.doc(id).get();
    return d.exists ? productoDesdeJson({'id': d.id, ...d.data()!}) : null;
  });

  Future<void> sincronizarCatalogo(List<Producto> products) async => _guard(
    () async {
      await _requireAdmin();
      final localDb = await DatabaseService.instance.database;
      for (final p in products) {
        final ref = _products.doc(p.id);
        final local = await localDb.query(
          'productos',
          columns: ['es_demo'],
          where: 'id = ?',
          whereArgs: [p.id],
          limit: 1,
        );
        final demo =
            local.isNotEmpty && (local.first['es_demo'] as num?)?.toInt() == 1;
        await firestore.runTransaction((tx) async {
          final old = await tx.get(ref);
          final fields = _productoFields(p)..remove('stock');
          fields['updatedAt'] = FieldValue.serverTimestamp();
          if (old.exists) {
            tx.update(ref, {
              ...fields,
              'demo': old.data()?['demo'] == true || demo,
            });
          } else {
            tx.set(ref, {...fields, 'stock': 0, 'demo': demo});
          }
        });
      }
    },
  );

  Future<Map<String, dynamic>> inicializarInventarioDemo() async =>
      _guard(() async {
        await _requireAdmin();
        final uid = _requireAuth();
        final user = auth.currentUser!;
        final marker = firestore.collection('settings').doc('demoInventoryV1');
        if ((await marker.get()).exists) {
          return {
            'alreadyInitialized': true,
            'stockInitialized': 0,
            'productsPreserved': (await _products.get()).size,
            'productsAdded': 0,
            'movementsCreated': 0,
          };
        }
        final demos = await _products.where('demo', isEqualTo: true).get();
        var initialized = 0, movements = 0;
        for (var i = 0; i < demos.docs.length; i++) {
          final ref = _products.doc(demos.docs[i].id);
          final movementRef = _movements.doc('demo_${demos.docs[i].id}');
          final stock = _demoStock(
            '${demos.docs[i].data()['category'] ?? ''}',
            i,
          );
          final existingHistory = await _movements
              .where('productId', isEqualTo: ref.id)
              .limit(1)
              .get();
          final changed = await firestore.runTransaction((tx) async {
            final product = await tx.get(ref);
            if (!product.exists ||
                (product.data()?['stock'] as num?)?.toInt() != 0 ||
                existingHistory.docs.isNotEmpty) {
              return false;
            }
            tx.update(ref, {
              'stock': stock,
              'updatedAt': FieldValue.serverTimestamp(),
            });
            if (stock > 0) {
              tx.set(movementRef, {
                'productId': ref.id,
                'type': 'adjustment',
                'quantity': stock,
                'stockBefore': 0,
                'stockAfter': stock,
                'createdAt': Timestamp.now(),
                'cashierUid': uid,
                'cashierName': user.displayName ?? user.email ?? uid,
                'reason': 'Stock de demostración',
                'demo': true,
              });
            }
            return true;
          });
          if (changed) {
            initialized++;
            if (stock > 0) movements++;
          }
        }
        await marker.set({
          'initializedAt': FieldValue.serverTimestamp(),
          'initializedBy': uid,
        });
        return {
          'alreadyInitialized': false,
          'stockInitialized': initialized,
          'productsPreserved': demos.size - initialized,
          'productsAdded': 0,
          'movementsCreated': movements,
        };
      });

  Future<Producto> actualizarProducto(Producto product) async =>
      _guard(() async {
        await _requireAdmin();
        final ref = _products.doc(product.id);
        final snap = await ref.get();
        if (!snap.exists) {
          throw const CentralApiException(
            'No se encontró el producto.',
            code: 'NOT_FOUND',
          );
        }
        final fields = _productoFields(product)..remove('stock');
        fields['updatedAt'] = FieldValue.serverTimestamp();
        await ref.update(fields);
        return productoDesdeJson({
          'id': product.id,
          ...snap.data()!,
          ...fields,
          'stock': snap.data()!['stock'],
        });
      });

  Future<(Producto, MovimientoInventario)> registrarMovimiento({
    required String productoId,
    required String tipo,
    required int cantidad,
    required String motivo,
    String? requestId,
  }) async => _guard(() async {
    await _requireAdmin();
    final uid = _requireAuth();
    final user = auth.currentUser!;
    final productRef = _products.doc(productoId);
    final movementRef = _movements.doc(
      requestId ?? '${DateTime.now().microsecondsSinceEpoch}_$productoId',
    );
    return firestore.runTransaction((tx) async {
      final p = await tx.get(productRef);
      final m = await tx.get(movementRef);
      if (!p.exists) {
        throw const CentralApiException(
          'No se encontró el producto.',
          code: 'NOT_FOUND',
        );
      }
      if (m.exists) {
        return (
          productoDesdeJson({'id': p.id, ...p.data()!}),
          movimientoDesdeJson({'id': m.id, ...m.data()!}),
        );
      }
      final before = (p.data()!['stock'] as num?)?.toInt() ?? 0;
      final after = tipo == 'adjustment'
          ? cantidad
          : before + (tipo == 'entry' ? cantidad : -cantidad);
      if (cantidad < 0 ||
          (tipo != 'adjustment' && cantidad == 0) ||
          after < 0) {
        throw const CentralApiException(
          'La cantidad o el stock no es válido.',
          code: 'INVALID_ARGUMENT',
        );
      }
      final now = Timestamp.now();
      final movement = {
        'productId': productoId,
        'type': tipo,
        'quantity': (after - before).abs(),
        'stockBefore': before,
        'stockAfter': after,
        'createdAt': now,
        'cashierUid': uid,
        'cashierName': user.displayName ?? user.email ?? uid,
        'reason': motivo,
        'demo': false,
      };
      tx.update(productRef, {
        'stock': after,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.set(movementRef, movement);
      return (
        productoDesdeJson({'id': p.id, ...p.data()!, 'stock': after}),
        movimientoDesdeJson({'id': movementRef.id, ...movement}),
      );
    });
  });

  Future<List<MovimientoInventario>> obtenerMovimientos({
    String? productoId,
    DateTime? desde,
    DateTime? hasta,
  }) async => _guard(() async {
    _requireAuth();
    final snap = await _movements
        .orderBy('createdAt', descending: true)
        .limit(1000)
        .get();
    return snap.docs
        .map((d) => movimientoDesdeJson({'id': d.id, ...d.data()}))
        .where(
          (m) =>
              (productoId == null || m.productoId == productoId) &&
              (desde == null || !m.fecha.isBefore(desde)) &&
              (hasta == null || !m.fecha.isAfter(hasta)),
        )
        .toList();
  });

  Future<List<Venta>> obtenerVentas({
    DateTime? desde,
    DateTime? hasta,
    String? id,
  }) async => _guard(() async {
    _requireAuth();
    if (id != null) {
      final d = await _sales.doc(id).get();
      return d.exists
          ? [
              ventaDesdeJson({
                'id': d.id,
                ...(d.data() ?? <String, dynamic>{}),
              }),
            ]
          : <Venta>[];
    }
    final snap = await _sales
        .orderBy('createdAt', descending: true)
        .limit(1000)
        .get();
    return snap.docs
        .map((d) => ventaDesdeJson({'id': d.id, ...d.data()}))
        .where(
          (v) =>
              (desde == null || !v.fecha.isBefore(desde)) &&
              (hasta == null || v.fecha.isBefore(hasta)),
        )
        .toList();
  });

  Future<Map<String, dynamic>> obtenerResumen({
    DateTime? desde,
    DateTime? hasta,
  }) async => _guard(() async {
    _requireAuth();
    final from = desde == null
        ? null
        : DateTime(desde.year, desde.month, desde.day);
    final to = hasta == null
        ? null
        : DateTime(hasta.year, hasta.month, hasta.day + 1);
    final results = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
      _sales.orderBy('createdAt', descending: true).limit(1000).get(),
      _movements.orderBy('createdAt', descending: true).limit(1000).get(),
      _products.get(),
    ]);
    final sales = results[0].docs.map((d) => {'id': d.id, ...d.data()}).where((
      s,
    ) {
      final dt = _asDate(s['createdAt']);
      return s['status'] == 'approved' &&
          (from == null || !dt.isBefore(from)) &&
          (to == null || dt.isBefore(to));
    }).toList();
    final products = results[2].docs;
    final movements = results[1].docs;
    final grouped = <String, Map<String, dynamic>>{};
    void add(String key, String label, int count, int total) {
      final row = grouped.putIfAbsent(
        key,
        () => {'label': label, 'count': 0, 'total_cents': 0},
      );
      row['count'] = (row['count'] as int) + count;
      row['total_cents'] = (row['total_cents'] as int) + total;
    }

    final byProduct = <String, Map<String, dynamic>>{},
        byCategory = <String, Map<String, dynamic>>{},
        daily = <String, Map<String, dynamic>>{};
    var units = 0;
    for (final s in sales) {
      add(
        'method:${s['method']}',
        '${s['method']}',
        1,
        (s['totalCents'] as num).toInt(),
      );
      add(
        'cashier:${s['cashierUid']}',
        '${s['cashierName'] ?? s['cashierUid']}',
        1,
        (s['totalCents'] as num).toInt(),
      );
      final date = _asDate(s['createdAt'])
          .toLocal()
          .toIso8601String()
          .substring(0, 10);
      final day = daily.putIfAbsent(
        date,
        () => {'date': date, 'count': 0, 'total_cents': 0},
      );
      day['count'] = (day['count'] as int) + 1;
      day['total_cents'] =
          (day['total_cents'] as int) + (s['totalCents'] as num).toInt();
      for (final raw in (s['details'] as List<dynamic>? ?? const [])) {
        final d = Map<String, dynamic>.from(raw as Map);
        final qty = (d['quantity'] as num).toInt();
        units += qty;
        final p = byProduct.putIfAbsent(
          '${d['productId']}',
          () => {'name': d['name'], 'units': 0, 'total_cents': 0},
        );
        p['units'] = (p['units'] as int) + qty;
        p['total_cents'] =
            (p['total_cents'] as int) + (d['subtotalCents'] as num).toInt();
        final cat = '${d['category'] ?? 'Sin categoría'}';
        final c = byCategory.putIfAbsent(
          cat,
          () => {'label': cat, 'units': 0, 'total_cents': 0},
        );
        c['units'] = (c['units'] as int) + qty;
        c['total_cents'] =
            (c['total_cents'] as int) + (d['subtotalCents'] as num).toInt();
      }
    }
    final productNames = {
      for (final p in products) p.id: '${p.data()['name'] ?? p.id}',
    };
    final moves = <String, Map<String, dynamic>>{};
    for (final d in movements) {
      final m = d.data();
      final date = _asDate(m['createdAt']);
      if (m['demo'] == true ||
          (from != null && date.isBefore(from)) ||
          (to != null && !date.isBefore(to))) {
        continue;
      }
      final id = '${m['productId']}';
      final row = moves.putIfAbsent(
        id,
        () => {'name': productNames[id] ?? id, 'count': 0, 'units': 0},
      );
      row['count'] = (row['count'] as int) + 1;
      row['units'] =
          (row['units'] as int) + ((m['quantity'] as num?)?.toInt() ?? 0);
    }
    final methodRows =
        grouped.entries
            .where((e) => e.key.startsWith('method:'))
            .map((e) => e.value)
            .toList()
          ..sort(
            (a, b) =>
                (b['total_cents'] as int).compareTo(a['total_cents'] as int),
          );
    final cashierRows =
        grouped.entries
            .where((e) => e.key.startsWith('cashier:'))
            .map(
              (e) => {
                'name': e.value['label'],
                'count': e.value['count'],
                'total_cents': e.value['total_cents'],
              },
            )
            .toList()
          ..sort(
            (a, b) =>
                (b['total_cents'] as int).compareTo(a['total_cents'] as int),
          );
    final byProducts = byProduct.values.toList()
      ..sort((a, b) => (b['units'] as int).compareTo(a['units'] as int));
    final lowStock = products
        .where((p) => p.data()['active'] == true)
        .map(
          (p) => {
            'name': p.data()['name'] ?? p.id,
            'stock': p.data()['stock'] ?? 0,
            'minimumStock': p.data()['minimumStock'] ?? 0,
          },
        )
        .where(
          (p) =>
              (p['stock'] as num) == 0 ||
              ((p['minimumStock'] as num) > 0 &&
                  (p['stock'] as num) <= (p['minimumStock'] as num)),
        )
        .toList();
    final saleTotal = sales.fold<int>(
      0,
      (n, s) => n + (s['totalCents'] as num).toInt(),
    );
    return {
      'totalCents': saleTotal,
      'salesCount': sales.length,
      'units': units,
      'byMethod': methodRows,
      'byCashier': cashierRows,
      'topProducts': byProducts.take(5).toList(),
      'daily': daily.values.toList(),
      'byCategory': byCategory.values.toList(),
      'inventoryMovements': moves.values.toList()
        ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int)),
      'lowStock': lowStock,
    };
  });

  Future<(int, int)> importarVentasLocales(List<Venta> sales) async =>
      _guard(() async {
        await _requireAdmin();
        var imported = 0, skipped = 0;
        for (final sale in sales) {
          final result = await _persistSale(
            ventaParaApi(sale),
            '',
            allowShortage: true,
            imported: true,
          );
          result['duplicate'] == true ? skipped++ : imported++;
        }
        return (imported, skipped);
      });

  Future<Map<String, dynamic>> sincronizarVentasOffline({
    required List<Venta> sales,
    required String deviceId,
  }) async => _guard(() async {
    _requireAuth();
    final receipts = <Map<String, dynamic>>[];
    for (final sale in sales) {
      receipts.add(
        await _persistSale(
          {...ventaParaApi(sale), 'deviceId': deviceId},
          deviceId,
          allowShortage: true,
        ),
      );
    }
    return {'receipts': receipts};
  });

  Future<List<Map<String, dynamic>>> obtenerConflictosInventario({
    bool incluirResueltos = false,
  }) async => _guard(() async {
    _requireAuth();
    final snap = await _conflicts
        .orderBy('createdAt', descending: true)
        .limit(1000)
        .get();
    return snap.docs
        .where((d) => incluirResueltos || d.data()['resolvedAt'] == null)
        .map((d) => {'id': d.id, ...d.data()})
        .toList();
  });

  Future<void> resolverConflictoInventario(Object id) async => _guard(() async {
    await _requireAdmin();
    await _conflicts.doc('$id').update({
      'resolvedAt': FieldValue.serverTimestamp(),
      'resolvedBy': _requireAuth(),
    });
  });

  Future<Map<String, dynamic>> cobrar({
    required String idempotencyKey,
    required Map<String, Object?> body,
  }) async => _guard(() async {
    final uid = _requireAuth();
    final user = auth.currentUser!;
    final method = body['method'];
    final items = body['items'] as List<dynamic>? ?? const [];
    final details = items.map((raw) {
      final i = Map<String, dynamic>.from(raw as Map);
      return {
        'productId': '${i['productId']}',
        'name': '${i['name']}',
        'brand': '${i['brand'] ?? ''}',
        'presentation': '${i['presentation'] ?? ''}',
        'category': '${i['category'] ?? ''}',
        'quantity': (i['quantity'] as num).toInt(),
        'unitPriceCents': (i['unitPriceCents'] as num).toInt(),
        'subtotalCents':
            (i['quantity'] as num).toInt() *
            (i['unitPriceCents'] as num).toInt(),
      };
    }).toList();
    final total = details.fold<int>(
      0,
      (n, d) => n + (d['subtotalCents'] as int),
    );
    final received = (body['amountReceivedCents'] as num?)?.toInt() ?? total;
    if (method == 'cash' && received < total) {
      throw const CentralApiException(
        'El efectivo recibido no cubre el total.',
        code: 'FAILED_PRECONDITION',
      );
    }
    final sale = {
      'id': idempotencyKey,
      'operationId': idempotencyKey,
      'cashierUid': uid,
      'cashierName': user.displayName ?? user.email ?? uid,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'subtotalCents': total,
      'totalCents': total,
      'method': method,
      'receivedCents': received,
      'changeCents': method == 'cash' ? received - total : 0,
      'status': 'approved',
      'details': details,
      'deviceId': body['deviceId'] ?? '',
    };
    final persisted = await _persistSale(
      sale,
      '${body['deviceId'] ?? ''}',
      allowShortage: false,
    );
    final saved = Map<String, dynamic>.from(persisted['sale'] as Map);
    final created = _asDate(saved['createdAt']);
    return {
      'data': {
        'operationId': idempotencyKey,
        'status': 'approved',
        'method': method,
        'totalCents': total,
        'amountReceivedCents': received,
        'changeCents': sale['changeCents'],
        'cashierUid': uid,
        'createdAt': created.toIso8601String(),
        'simulated': true,
        'centralized': true,
        'stockUpdates': persisted['stockUpdates'] ?? [],
      },
      'duplicate': persisted['duplicate'] == true,
    };
  });

  Future<Map<String, dynamic>> _persistSale(
    Map<String, dynamic> sale,
    String deviceId, {
    required bool allowShortage,
    bool imported = false,
  }) async {
    final uid = _requireAuth();
    final user = auth.currentUser!;
    final id = sale['id'];
    final details = sale['details'];
    if (id is! String || id.isEmpty || details is! List || details.isEmpty) {
      throw const CentralApiException(
        'Venta inválida.',
        code: 'INVALID_ARGUMENT',
      );
    }
    final method = sale['method'];
    if (!['cash', 'card', 'qr'].contains(method)) {
      throw const CentralApiException(
        'Medio de pago inválido.',
        code: 'INVALID_ARGUMENT',
      );
    }
    var total = 0;
    final normalized = details.map((raw) {
      final d = Map<String, dynamic>.from(raw as Map);
      final qty = (d['quantity'] as num).toInt();
      final price = (d['unitPriceCents'] as num).toInt();
      final subtotal = (d['subtotalCents'] as num?)?.toInt() ?? qty * price;
      if (qty <= 0 || price < 0 || subtotal != qty * price) {
        throw const CentralApiException(
          'Detalle de venta inválido.',
          code: 'INVALID_ARGUMENT',
        );
      }
      total += subtotal;
      return {
        ...d,
        'productId': '${d['productId']}',
        'name': '${d['name']}',
        'brand': '${d['brand'] ?? ''}',
        'presentation': '${d['presentation'] ?? ''}',
        'category': '${d['category'] ?? ''}',
        'quantity': qty,
        'unitPriceCents': price,
        'subtotalCents': subtotal,
      };
    }).toList();
    if (total != (sale['totalCents'] as num).toInt()) {
      throw const CentralApiException(
        'El total de la venta no coincide.',
        code: 'INVALID_ARGUMENT',
      );
    }
    final fingerprint = '$method|$total|${normalized.toString()}';
    final saleRef = _sales.doc(id);
    final productRefs = imported
        ? <String, DocumentReference<Map<String, dynamic>>>{}
        : {
            for (final d in normalized)
              '${d['productId']}': _products.doc('${d['productId']}'),
          };
    return firestore.runTransaction((tx) async {
      final existing = await tx.get(saleRef);
      if (existing.exists) {
        if (existing.data()?['fingerprint'] != null &&
            existing.data()!['fingerprint'] != fingerprint) {
          throw const CentralApiException(
            'Este ID de venta ya se usó con otros datos.',
            code: 'ALREADY_EXISTS',
          );
        }
        return {
          'duplicate': true,
          'sale': {'id': existing.id, ...existing.data()!},
          'conflicts': existing.data()?['conflicts'] ?? [],
        };
      }
      final productSnaps = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final entry in productRefs.entries) {
        productSnaps[entry.key] = await tx.get(entry.value);
      }
      final requested = <String, int>{};
      final names = <String, String>{};
      if (!imported) {
        for (final d in normalized) {
          final productId = '${d['productId']}';
          requested[productId] =
              (requested[productId] ?? 0) + (d['quantity'] as int);
          names[productId] = '${d['name']}';
        }
      }
      final conflicts = <Map<String, dynamic>>[];
      final updates = <String, Map<String, dynamic>>{};
      for (final e in requested.entries) {
        final snap = productSnaps[e.key];
        final available = snap?.exists == true
            ? ((snap!.data()?['stock'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30)
            : 0;
        if (!allowShortage &&
            (snap?.exists != true || snap!.data()?['active'] != true)) {
          throw const CentralApiException(
            'Producto no encontrado o inactivo.',
            code: 'NOT_FOUND',
          );
        }
        if (!allowShortage && available < e.value) {
          throw const CentralApiException(
            'No hay stock suficiente; actualiza el catálogo e inténtalo de nuevo.',
            code: 'FAILED_PRECONDITION',
          );
        }
        final consumed = e.value < available ? e.value : available;
        if (snap?.exists == true) {
          updates[e.key] = {
            'ref': productRefs[e.key]!,
            'before': available,
            'used': consumed,
          };
        }
        if (available < e.value) {
          conflicts.add({
            'productId': e.key,
            'productName': names[e.key]!,
            'requestedQuantity': e.value,
            'availableStock': available,
            'shortageQuantity': e.value - available,
          });
        }
      }
      final created = Timestamp.fromDate(
        DateTime.tryParse('${sale['createdAt']}')?.toUtc() ??
            DateTime.now().toUtc(),
      );
      for (final entry in updates.entries) {
        final u = entry.value;
        final before = u['before'] as int,
            used = u['used'] as int,
            after = before - used;
        if (used > 0) {
          tx.update(u['ref'] as DocumentReference<Map<String, dynamic>>, {
            'stock': after,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          tx.set(_movements.doc('${id}_${entry.key}'), {
            'productId': entry.key,
            'type': 'sale_exit',
            'quantity': used,
            'stockBefore': before,
            'stockAfter': after,
            'createdAt': created,
            'cashierUid': imported ? (sale['cashierUid'] ?? uid) : uid,
            'cashierName': imported
                ? (sale['cashierName'] ?? user.email ?? uid)
                : (user.displayName ?? user.email ?? uid),
            'reason': 'Venta $id',
            'demo': false,
          });
        }
      }
      final saved = {
        'paymentOperationId': sale['operationId'] ?? id,
        'cashierUid': imported ? (sale['cashierUid'] ?? uid) : uid,
        'cashierName': imported
            ? (sale['cashierName'] ?? uid)
            : (user.displayName ?? user.email ?? uid),
        'createdAt': created,
        'subtotalCents': (sale['subtotalCents'] as num?)?.toInt() ?? total,
        'totalCents': total,
        'method': method,
        'status': 'approved',
        'deviceId': deviceId,
        'importedLocal': imported,
        'fingerprint': fingerprint,
        'details': normalized,
        'conflicts': conflicts,
        'payment': {
          'receivedCents': sale['receivedCents'] ?? total,
          'changeCents': sale['changeCents'] ?? 0,
          'status': 'approved',
          'simulated': true,
        },
      };
      tx.set(saleRef, saved);
      for (var i = 0; i < conflicts.length; i++) {
        tx.set(_conflicts.doc('${id}_$i'), {
          ...conflicts[i],
          'saleId': id,
          'cashierUid': uid,
          'cashierName': user.displayName ?? user.email ?? uid,
          'deviceId': deviceId,
          'createdAt': created,
          'resolvedAt': null,
        });
      }
      return {
        'duplicate': false,
        'sale': {'id': id, ...saved},
        'conflicts': conflicts,
        'stockUpdates': updates.entries
            .map(
              (e) => {
                'productId': e.key,
                'stock': (e.value['before'] as int) - (e.value['used'] as int),
              },
            )
            .toList(),
      };
    });
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on CentralApiException {
      rethrow;
    } on FirebaseException catch (e) {
      final network =
          e.code == 'unavailable' ||
          e.code == 'deadline-exceeded' ||
          e.code == 'network-request-failed';
      throw CentralApiException(
        network
            ? 'Firebase no está disponible; la operación se conservará en este teléfono.'
            : (e.message ?? 'Firestore rechazó la operación.'),
        code: network ? 'NETWORK_ERROR' : e.code.toUpperCase(),
      );
    }
  }

  String _requireAuth() {
    final uid = auth.currentUser?.uid;
    if (uid == null) {
      throw const CentralApiException(
        'Inicia sesión para sincronizar.',
        code: 'UNAUTHENTICATED',
      );
    }
    return uid;
  }

  Future<void> _requireAdmin() async {
    final uid = _requireAuth();
    final doc = await firestore.collection('admins').doc(uid).get();
    if (!doc.exists) {
      throw const CentralApiException(
        'Esta acción requiere permisos de administrador.',
        code: 'PERMISSION_DENIED',
      );
    }
  }

  Map<String, Object?> _productoFields(Producto p) => {
    'name': p.nombre,
    'brand': p.marca,
    'presentation': p.presentacion,
    'category': p.categoria,
    'priceCents': p.precioCentimos,
    'barcode': p.codigoBarras,
    'imagePath': p.imagenPath,
    'active': p.activo,
    'minimumStock': p.stockMinimo,
  };

  int _demoStock(String category, int index) {
    if ((index + 1) % 13 == 0) return 0;
    if ((index + 1) % 13 == 1) return 2;
    if ((index + 1) % 13 == 2) return 4;
    final base = switch (category.toLowerCase()) {
      'abarrotes' => 16,
      'bebidas' => 20,
      'lácteos' || 'lacteos' => 10,
      'snacks y galletas' => 12,
      'limpieza' => 8,
      'cuidado personal' => 7,
      _ => 6,
    };
    return base + ((index * 7) % 11);
  }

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
        id: int.tryParse('${m['id']}'),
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
        fecha: _asDate(m['createdAt']),
        usuarioUid: m['cashierUid'] as String? ?? '',
        usuarioNombre: m['cashierName'] as String? ?? '',
        motivo: m['reason'] as String? ?? '',
        esDemo: m['demo'] == true,
      );

  Venta ventaDesdeJson(Map<String, dynamic> row) {
    final payment = row['payment'] as Map<String, dynamic>? ?? row;
    final details = (row['details'] as List<dynamic>? ?? const []).map((raw) {
      final d = Map<String, dynamic>.from(raw as Map);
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
      fecha: _asDate(row['createdAt']),
      cajeroUid: row['cashierUid'] as String,
      cajeroNombre: row['cashierName'] as String?,
      subtotalCentimos: (row['subtotalCents'] as num).toInt(),
      totalCentimos: (row['totalCents'] as num).toInt(),
      estado: row['status'] as String,
      medioPago: row['method'] as String,
      importeRecibidoCentimos: (payment['receivedCents'] as num?)?.toInt() ?? 0,
      vueltoCentimos: (payment['changeCents'] as num?)?.toInt() ?? 0,
      estadoPago: payment['status'] as String? ?? 'approved',
      detalles: details,
    );
  }

  DateTime _asDate(Object? value) =>
      value is Timestamp ? value.toDate() : DateTime.parse('$value');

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
    'status': sale.estado,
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
}

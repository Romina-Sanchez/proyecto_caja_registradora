import 'dart:convert';
import 'dart:io';

import 'package:caja_registradora/models/item_compra.dart';
import 'package:caja_registradora/models/producto.dart';
import 'package:caja_registradora/services/catalogo_service.dart';
import 'package:caja_registradora/services/database_service.dart';
import 'package:caja_registradora/services/resumen_ventas_service.dart';
import 'package:caja_registradora/services/ventas_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late Directory tempDirectory;
  late String databasePath;

  setUpAll(() => sqfliteFfiInit());

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('caja-ventas-');
    databasePath = '${tempDirectory.path}${Platform.pathSeparator}sales.db';
    db = await databaseFactoryFfi.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 6,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (database, _) async {
          await database.execute('''
            CREATE TABLE productos (
              id TEXT PRIMARY KEY,
              nombre TEXT NOT NULL DEFAULT '',
              precio_centimos INTEGER NOT NULL,
              categoria TEXT NOT NULL DEFAULT '',
              codigo_barras TEXT,
              marca TEXT NOT NULL DEFAULT '',
              presentacion TEXT NOT NULL DEFAULT '',
              imagen_path TEXT,
              activo INTEGER NOT NULL DEFAULT 1,
              es_demo INTEGER NOT NULL DEFAULT 0,
              stock_actual INTEGER NOT NULL DEFAULT 0 CHECK (stock_actual >= 0),
              stock_minimo INTEGER NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0)
            )
          ''');
          await database.insert('productos', {
            'id': 'p1',
            'nombre': 'Leche',
            'precio_centimos': 450,
            'categoria': 'Lácteos',
            'marca': 'Gloria',
            'presentacion': '400 g',
            'stock_actual': 10,
          });
          await database.insert('productos', {
            'id': 'p2',
            'nombre': 'Galletas',
            'precio_centimos': 900,
            'categoria': 'Snacks',
            'stock_actual': 10,
          });
        },
      ),
    );
    await DatabaseService.crearTablasVentas(db);
    await DatabaseService.crearTablaMovimientosInventario(db);
    await DatabaseService.crearTablaSincronizacionVentas(db);
    DatabaseService.usarBaseDatosDePrueba(db);
  });

  tearDown(() async {
    DatabaseService.usarBaseDatosDePrueba(null);
    await db.close();
    await tempDirectory.delete(recursive: true);
  });

  test(
    'guarda una venta aprobada, detalles históricos y pagos en una transacción',
    () async {
      final product = Producto(
        id: 'p1',
        nombre: 'Leche',
        marca: 'Gloria',
        presentacion: '400 g',
        categoria: 'Lácteos',
        precioCentimos: 450,
      );
      final items = [ItemCompra(producto: product, cantidad: 2)];
      final payload = {
        'ok': true,
        'duplicate': false,
        'data': {
          'operationId': 'operation-1',
          'status': 'approved',
          'method': 'cash',
          'totalCents': 900,
          'amountReceivedCents': 1000,
          'changeCents': 100,
          'cashierUid': 'uid-1',
          'createdAt': DateTime.utc(2026, 11, 27, 12).toIso8601String(),
          'simulated': false,
        },
      };
      final service = VentasService(
        client: MockClient(
          (_) async => http.Response(jsonEncode(payload), 200),
        ),
        baseUrl: 'https://test.invalid',
        cashierProvider: () async =>
            const CajeroSesion(uid: 'uid-1', nombre: 'Cajera', token: 'token'),
      );
      final result = await service.cobrar(
        items: items,
        medioPago: 'cash',
        importeRecibidoCentimos: 1000,
      );

      expect(result.aprobada, isTrue);
      expect(
        result.venta!.detalles.single.nombreHistorico,
        'Leche · Gloria · 400 g',
      );
      expect(result.venta!.detalles.single.precioUnitarioCentimos, 450);
      expect(result.venta!.detalles.single.subtotalCentimos, 900);
      final productoTrasVenta = (await db.query(
        'productos',
        where: 'id = ?',
        whereArgs: ['p1'],
      )).single;
      expect(productoTrasVenta['stock_actual'], 8);
      final movimientos = await db.query(
        'movimientos_inventario',
        where: 'producto_id = ?',
        whereArgs: ['p1'],
      );
      expect(movimientos, hasLength(1));
      expect(movimientos.single['tipo'], 'salida_venta');

      // A later catalog edit cannot change the stored sale snapshot.
      await db.update(
        'productos',
        {'precio_centimos': 990},
        where: 'id = ?',
        whereArgs: ['p1'],
      );
      final historyCopy = await service.obtenerVenta('operation-1');
      expect(historyCopy!.detalles.single.precioUnitarioCentimos, 450);
      service.close();
    },
  );

  test(
    'una venta offline queda pendiente en la cola local y descuenta su stock',
    () async {
      final service = VentasService(
        client: MockClient((_) async => throw StateError('sin red')),
        baseUrl: 'https://offline.invalid',
        centralMode: true,
        cashierProvider: () async =>
            const CajeroSesion(uid: 'uid-1', nombre: 'Cajera', token: ''),
      );
      final item = ItemCompra(
        producto: Producto(
          id: 'p1',
          nombre: 'Leche',
          categoria: 'Lácteos',
          precioCentimos: 450,
        ),
        cantidad: 2,
      );

      final result = await service.cobrar(
        items: [item],
        medioPago: 'card',
        importeRecibidoCentimos: 900,
      );

      expect(result.aprobada, isTrue);
      expect(result.cobro.simulado, isTrue);
      final sales = await db.query('ventas');
      expect(sales, hasLength(1));
      final queue = await db.query('sincronizacion_ventas');
      expect(queue, hasLength(1));
      expect(queue.single['estado'], 'pending');
      expect(queue.single['dispositivo_id'], isNotEmpty);
      expect(
        (await db.query(
          'productos',
          where: 'id=?',
          whereArgs: ['p1'],
        )).single['stock_actual'],
        8,
      );
      service.close();
    },
  );

  test(
    'conserva historial en SQLite sin conexión y evita duplicar operación',
    () async {
      final payload = {
        'ok': true,
        'duplicate': true,
        'data': {
          'operationId': 'operation-2',
          'status': 'approved',
          'method': 'card',
          'totalCents': 900,
          'amountReceivedCents': 900,
          'changeCents': 0,
          'cashierUid': 'uid-1',
          'createdAt': DateTime.utc(2026, 11, 27, 13).toIso8601String(),
          'simulated': true,
        },
      };
      final service = VentasService(
        client: MockClient(
          (_) async => http.Response(jsonEncode(payload), 200),
        ),
        baseUrl: 'https://test.invalid',
        cashierProvider: () async =>
            const CajeroSesion(uid: 'uid-1', nombre: 'Cajera', token: 'token'),
      );
      final item = ItemCompra(
        producto: Producto(
          id: 'p2',
          nombre: 'Galletas',
          categoria: 'Snacks',
          precioCentimos: 900,
        ),
      );
      await service.cobrar(
        items: [item],
        medioPago: 'card',
        importeRecibidoCentimos: 900,
      );
      await service.cobrar(
        items: [item],
        medioPago: 'card',
        importeRecibidoCentimos: 900,
      );

      final history = await service.obtenerHistorial();
      final saleRows = await db.query('ventas');
      final detailRows = await db.query('detalles_venta');
      final paymentRows = await db.query('pagos');
      expect(history, hasLength(1));
      expect(saleRows, hasLength(1));
      expect(detailRows, hasLength(1));
      expect(paymentRows, hasLength(1));
      final productoTrasReintento = (await db.query(
        'productos',
        where: 'id = ?',
        whereArgs: ['p2'],
      )).single;
      expect(productoTrasReintento['stock_actual'], 9);
      final movimientosVenta = await db.query(
        'movimientos_inventario',
        where: 'producto_id = ?',
        whereArgs: ['p2'],
      );
      expect(movimientosVenta, hasLength(1));
      expect(
        history.single.detalles,
        isEmpty,
      ); // list rows load details on receipt open
      final detail = await service.obtenerVenta('operation-2');
      expect(detail!.detalles.single.nombre, 'Galletas');
      service.close();

      // Simula cerrar y volver a abrir la app: el historial sigue en SQLite,
      // aunque la nueva instancia HTTP no se usa para consultarlo.
      await db.close();
      db = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(version: 6),
      );
      DatabaseService.usarBaseDatosDePrueba(db);
      final offlineService = VentasService(
        client: MockClient((_) async => throw StateError('red no disponible')),
        baseUrl: 'https://offline.invalid',
      );
      final reloadedHistory = await offlineService.obtenerHistorial();
      expect(reloadedHistory, hasLength(1));
      expect(reloadedHistory.single.id, 'operation-2');
      offlineService.close();
    },
  );

  test('una actualización de catálogo conserva el stock reducido por ventas pendientes', () async {
    await db.insert('ventas', {
      'id': 'pending-cache-sale',
      'fecha': DateTime.now().toUtc().toIso8601String(),
      'cajero_uid': 'uid-1',
      'subtotal_centimos': 900,
      'total_centimos': 900,
      'estado': 'approved',
      'medio_pago': 'card',
      'importe_recibido_centimos': 900,
      'vuelto_centimos': 0,
      'estado_pago': 'approved',
    });
    await db.insert('detalles_venta', {
      'venta_id': 'pending-cache-sale',
      'producto_id': 'p1',
      'producto_nombre': 'Leche',
      'producto_marca': '',
      'producto_presentacion': '',
      'producto_categoria': 'Lácteos',
      'cantidad': 2,
      'precio_unitario_centimos': 450,
      'subtotal_centimos': 900,
    });
    await db.insert('sincronizacion_ventas', {
      'venta_id': 'pending-cache-sale',
      'dispositivo_id': 'terminal-a',
      'estado': 'pending',
      'actualizado_en': DateTime.now().toUtc().toIso8601String(),
    });

    await CatalogoService.guardarInstantaneaCentral(
      const Producto(
        id: 'p1',
        nombre: 'Leche',
        categoria: 'Lácteos',
        precioCentimos: 450,
        stockActual: 8,
      ),
    );

    final cached = (await db.query(
      'productos',
      where: 'id=?',
      whereArgs: ['p1'],
    )).single;
    expect(cached['stock_actual'], 6);
  });

  test(
    'la cola nueva no incorpora las ventas históricas automáticamente',
    () async {
      await db.insert('ventas', {
        'id': 'legacy-sale',
        'fecha': DateTime.now().toUtc().toIso8601String(),
        'cajero_uid': 'uid-1',
        'subtotal_centimos': 450,
        'total_centimos': 450,
        'estado': 'approved',
        'medio_pago': 'cash',
        'importe_recibido_centimos': 450,
        'vuelto_centimos': 0,
        'estado_pago': 'approved',
      });

      expect(await db.query('sincronizacion_ventas'), isEmpty);
    },
  );

  test(
    'el resumen respeta el día elegido y agrupa productos y medios',
    () async {
      final ahora = DateTime.now();
      final hoy = DateTime(ahora.year, ahora.month, ahora.day);
      final ayer = hoy.subtract(const Duration(days: 1));
      Future<void> insertarVenta(
        String id,
        DateTime fecha,
        int total,
        String medio,
        String producto,
        int cantidad,
      ) async {
        await db.insert('ventas', {
          'id': id,
          'fecha': fecha.toUtc().toIso8601String(),
          'cajero_uid': 'uid-1',
          'cajero_nombre': 'Cajera',
          'subtotal_centimos': total,
          'total_centimos': total,
          'estado': 'approved',
          'medio_pago': medio,
          'importe_recibido_centimos': total,
          'vuelto_centimos': 0,
          'estado_pago': 'approved',
        });
        await db.insert('detalles_venta', {
          'venta_id': id,
          'producto_id': producto,
          'producto_nombre': producto == 'p1' ? 'Leche' : 'Galletas',
          'producto_marca': '',
          'producto_presentacion': '',
          'producto_categoria': producto == 'p1' ? 'Lácteos' : 'Snacks',
          'cantidad': cantidad,
          'precio_unitario_centimos': total ~/ cantidad,
          'subtotal_centimos': total,
        });
      }

      await insertarVenta(
        'sale-today-1',
        hoy.add(const Duration(hours: 9)),
        900,
        'cash',
        'p1',
        2,
      );
      await insertarVenta(
        'sale-today-2',
        hoy.add(const Duration(hours: 12)),
        900,
        'card',
        'p2',
        1,
      );
      await insertarVenta(
        'sale-yesterday',
        ayer.add(const Duration(hours: 10)),
        450,
        'cash',
        'p1',
        1,
      );

      final summary = await ResumenVentasService().obtenerResumen(
        desde: hoy,
        hasta: hoy,
      );
      expect(summary.totalCentimos, 1800);
      expect(summary.ventasCompletadas, 2);
      expect(summary.unidadesVendidas, 3);
      expect(summary.promedioCentimos, 900);
      expect(summary.porMedioPago.map((dato) => dato.etiqueta).toSet(), {
        'cash',
        'card',
      });
      expect(summary.productosMasVendidos.first.etiqueta, 'Leche');
      expect(summary.productosMasVendidos.first.cantidad, 2);
      expect(
        summary.unidadesPorCategoria.map((dato) => dato.etiqueta).toSet(),
        {'Lácteos', 'Snacks'},
      );

      final rango = await ResumenVentasService().obtenerResumen(
        desde: ayer,
        hasta: hoy,
      );
      expect(rango.totalCentimos, 2250);
      expect(rango.ventasCompletadas, 3);
      expect(rango.unidadesVendidas, 4);
    },
  );

  test(
    'stock insuficiente revierte todo el guardado local de la venta',
    () async {
      final response = {
        'ok': true,
        'duplicate': false,
        'data': {
          'operationId': 'operation-insufficient',
          'status': 'approved',
          'method': 'cash',
          'totalCents': 4950,
          'amountReceivedCents': 5000,
          'changeCents': 50,
          'cashierUid': 'uid-1',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'simulated': false,
        },
      };
      final service = VentasService(
        client: MockClient(
          (_) async => http.Response(jsonEncode(response), 200),
        ),
        baseUrl: 'https://test.invalid',
        cashierProvider: () async =>
            const CajeroSesion(uid: 'uid-1', nombre: 'Cajera', token: 'token'),
      );
      final item = ItemCompra(
        producto: Producto(
          id: 'p1',
          nombre: 'Leche',
          categoria: 'Lácteos',
          precioCentimos: 450,
        ),
        cantidad: 11,
      );
      await expectLater(
        service.cobrar(
          items: [item],
          medioPago: 'cash',
          importeRecibidoCentimos: 5000,
        ),
        throwsA(isA<VentasException>()),
      );
      expect(await db.query('ventas'), isEmpty);
      expect(await db.query('detalles_venta'), isEmpty);
      expect(await db.query('pagos'), isEmpty);
      expect(await db.query('movimientos_inventario'), isEmpty);
      final producto = (await db.query(
        'productos',
        where: 'id = ?',
        whereArgs: ['p1'],
      )).single;
      expect(producto['stock_actual'], 10);
      service.close();
    },
  );
}

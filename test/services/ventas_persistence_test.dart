import 'dart:convert';
import 'dart:io';

import 'package:caja_registradora/models/item_compra.dart';
import 'package:caja_registradora/models/producto.dart';
import 'package:caja_registradora/services/database_service.dart';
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
        version: 4,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (database, _) async {
          await database.execute('''
            CREATE TABLE productos (
              id TEXT PRIMARY KEY,
              precio_centimos INTEGER NOT NULL
            )
          ''');
          await database.insert('productos', {
            'id': 'p1',
            'precio_centimos': 450,
          });
        },
      ),
    );
    // Simula la migración v4 -> v5 sin recrear el catálogo.
    await DatabaseService.crearTablasVentas(db);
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
      expect(await db.query('productos'), hasLength(1));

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
        options: OpenDatabaseOptions(version: 4),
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
}

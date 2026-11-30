import 'package:caja_registradora/models/producto.dart';
import 'package:caja_registradora/services/carrito_service.dart';
import 'package:caja_registradora/services/database_service.dart';
import 'package:caja_registradora/services/inventario_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  const actor = ResponsableInventario(
    uid: 'cashier-1',
    nombre: 'Cajera de prueba',
  );

  setUpAll(() => sqfliteFfiInit());

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 5,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (database, _) async {
          await database.execute('''
            CREATE TABLE productos (
              id TEXT PRIMARY KEY,
              nombre TEXT NOT NULL,
              precio_centimos INTEGER NOT NULL,
              categoria TEXT NOT NULL,
              codigo_barras TEXT,
              marca TEXT NOT NULL DEFAULT '',
              presentacion TEXT NOT NULL DEFAULT '',
              imagen_path TEXT,
              activo INTEGER NOT NULL DEFAULT 1,
              es_demo INTEGER NOT NULL DEFAULT 0
            )
          ''');
          await database.insert('productos', {
            'id': 'manual-1',
            'nombre': 'Producto personalizado',
            'precio_centimos': 1234,
            'categoria': 'Abarrotes',
            'codigo_barras': '12345678',
            'marca': 'Mi marca',
            'presentacion': '1 unidad',
          });
          await database.execute('''
            CREATE TABLE detalles_venta (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              producto_id TEXT NOT NULL,
              producto_nombre TEXT NOT NULL,
              producto_marca TEXT NOT NULL DEFAULT '',
              producto_presentacion TEXT NOT NULL DEFAULT '',
              cantidad INTEGER NOT NULL,
              precio_unitario_centimos INTEGER NOT NULL,
              subtotal_centimos INTEGER NOT NULL
            )
          ''');
          await database.insert('detalles_venta', {
            'producto_id': 'manual-1',
            'producto_nombre': 'Producto personalizado',
            'cantidad': 1,
            'precio_unitario_centimos': 1234,
            'subtotal_centimos': 1234,
          });
        },
      ),
    );
    // Ejecuta la misma migración SQLite v5 -> v6 usada por la app.
    await DatabaseService.migrarInventarioV6(db, versionAnterior: 5);
    DatabaseService.usarBaseDatosDePrueba(db);
  });

  tearDown(() async {
    DatabaseService.usarBaseDatosDePrueba(null);
    await db.close();
  });

  test(
    'migración v5 a v6 conserva catálogo y ventas y deja stock previo en cero',
    () async {
      final product = (await db.query('productos')).single;
      final detail = (await db.query('detalles_venta')).single;
      expect(product['nombre'], 'Producto personalizado');
      expect(product['precio_centimos'], 1234);
      expect(product['codigo_barras'], '12345678');
      expect(product['stock_actual'], 0);
      expect(product['stock_minimo'], 0);
      expect(detail['producto_nombre'], 'Producto personalizado');
      expect(detail['precio_unitario_centimos'], 1234);
      expect(detail['producto_categoria'], '');
      expect(await db.query('movimientos_inventario'), isEmpty);
      await expectLater(
        db.update('productos', {'stock_actual': -1}),
        throwsA(isA<DatabaseException>()),
      );
    },
  );

  test(
    'entradas, salidas y ajustes registran auditoría y bloquean stock negativo',
    () async {
      final service = InventarioService(responsableProvider: () async => actor);
      final entrada = await service.registrarEntrada(
        productoId: 'manual-1',
        cantidad: 10,
        motivo: 'Reposición recibida',
      );
      expect(entrada.stockActual, 10);
      final salida = await service.registrarSalida(
        productoId: 'manual-1',
        cantidad: 3,
        motivo: 'Envase dañado',
      );
      expect(salida.stockActual, 7);
      final ajuste = await service.ajustarStock(
        productoId: 'manual-1',
        nuevoStock: 5,
        motivo: 'Conteo físico',
      );
      expect(ajuste.stockActual, 5);
      expect(
        () => service.registrarSalida(
          productoId: 'manual-1',
          cantidad: 6,
          motivo: 'Prueba de límite',
        ),
        throwsA(isA<InventarioException>()),
      );

      final movimientos = await service.obtenerMovimientos('manual-1');
      expect(movimientos.map((m) => m.tipo), [
        'ajuste',
        'salida_manual',
        'entrada',
      ]);
      expect(movimientos.last.usuarioUid, actor.uid);
      expect(movimientos.last.motivo, 'Reposición recibida');
      expect((await db.query('productos')).single['stock_actual'], 5);
      expect(await db.query('movimientos_inventario'), hasLength(3));

      await service.actualizarStockMinimo('manual-1', 5);
      final updated = Producto.fromMap((await db.query('productos')).single);
      expect(updated.pocasExistencias, isTrue);
      await service.ajustarStock(
        productoId: 'manual-1',
        nuevoStock: 0,
        motivo: 'Conteo sin unidades',
      );
      final exhausted = Producto.fromMap((await db.query('productos')).single);
      expect(exhausted.agotado, isTrue);
    },
  );

  test('stock demo es idempotente y conserva productos con datos previos', () async {
    await db.insert('productos', {
      'id': 'demo-1',
      'nombre': 'Bebida demo',
      'precio_centimos': 321,
      'categoria': 'Bebidas',
      'es_demo': 1,
    });
    await db.insert('productos', {
      'id': 'demo-2',
      'nombre': 'Arroz demo',
      'precio_centimos': 654,
      'categoria': 'Abarrotes',
      'es_demo': 1,
      'stock_actual': 9,
      'stock_minimo': 2,
    });
    final service = InventarioService(responsableProvider: () async => actor);

    final first = await service.inicializarStockDemostracion();
    final second = await service.inicializarStockDemostracion();
    final demo = await db.query('productos', where: 'id = ?', whereArgs: ['demo-1']);
    final existing = await db.query('productos', where: 'id = ?', whereArgs: ['demo-2']);
    final movements = await db.query(
      'movimientos_inventario',
      where: 'producto_id = ?',
      whereArgs: ['demo-1'],
    );

    expect(first.inicializados, 1);
    expect(second.inicializados, 0);
    expect(demo.single['stock_actual'], greaterThan(0));
    expect(demo.single['stock_minimo'], greaterThan(0));
    expect(demo.single['precio_centimos'], 321);
    expect(movements, hasLength(1));
    expect(movements.single['es_demo'], 1);
    expect(movements.single['motivo'], 'Stock ficticio de demostración v1');
    expect(existing.single['stock_actual'], 9);
    expect(existing.single['stock_minimo'], 2);
    expect(existing.single['precio_centimos'], 654);
  });

  test(
    'carrito serializa solicitudes y no supera stock ni agrega agotados',
    () async {
      final service = CarritoService(
        productoLookup: (id) async => Producto(
          id: id,
          nombre: id == 'p0' ? 'Agotado' : 'Disponible',
          categoria: 'Abarrotes',
          precioCentimos: 100,
          stockActual: id == 'p0' ? 0 : 2,
        ),
      );
      final producto = Producto(
        id: 'p1',
        nombre: 'Disponible',
        categoria: 'Abarrotes',
        precioCentimos: 100,
        stockActual: 2,
      );
      final resultados = await Future.wait([
        service.agregarProducto(producto),
        service.agregarProducto(producto),
        service.agregarProducto(producto),
      ]);
      expect(resultados.where((value) => value == null), hasLength(2));
      expect(resultados.whereType<String>(), hasLength(1));
      expect(service.items.single.cantidad, 2);
      expect(
        await service.agregarProducto(
          const Producto(
            id: 'p0',
            nombre: 'Agotado',
            categoria: 'Abarrotes',
            precioCentimos: 100,
          ),
        ),
        contains('agotado'),
      );
      service.dispose();
    },
  );
}

import 'package:firebase_auth/firebase_auth.dart';
import 'package:sqflite/sqflite.dart';

import '../models/movimiento_inventario.dart';
import '../models/producto.dart';
import 'catalogo_service.dart';
import 'central_api_service.dart';
import 'database_service.dart';

class ResponsableInventario {
  final String uid;
  final String nombre;
  const ResponsableInventario({required this.uid, required this.nombre});
}

class InventarioException implements Exception {
  final String message;
  const InventarioException(this.message);
  @override
  String toString() => message;
}

class InventarioService {
  InventarioService({this.responsableProvider});

  final Future<ResponsableInventario?> Function()? responsableProvider;

  Future<ResultadoInicializacionDemo> inicializarStockDemostracion() async {
    if (centralSyncEnabled) {
      final result = await CentralApiService.instance
          .inicializarInventarioDemo();
      return ResultadoInicializacionDemo(
        inicializados: (result['stockInitialized'] as num).toInt(),
        omitidos: (result['productsPreserved'] as num).toInt(),
        movimientosCreados: (result['movementsCreated'] as num).toInt(),
        productosCreados: (result['productsAdded'] as num).toInt(),
        yaInicializado: result['alreadyInitialized'] == true,
      );
    }

    final db = await DatabaseService.instance.database;
    final actor = await _responsable();
    const motivo = 'Stock ficticio de demostración v1';
    return db.transaction((txn) async {
      final products = await txn.query(
        'productos',
        columns: ['id', 'categoria', 'stock_actual', 'stock_minimo'],
        where: 'es_demo = 1',
        orderBy: 'id',
      );
      var inicializados = 0;
      var omitidos = 0;
      for (var index = 0; index < products.length; index++) {
        final product = products[index];
        final id = product['id'] as String;
        final history = await txn.query(
          'movimientos_inventario',
          columns: ['id'],
          where: 'producto_id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final stock = (product['stock_actual'] as num).toInt();
        if (stock != 0 || history.isNotEmpty) {
          omitidos++;
          continue;
        }

        final category = (product['categoria'] as String).toLowerCase();
        final profile = _perfilStockDemo(category, index);
        if (profile.$1 == 0) {
          await txn.update(
            'productos',
            {'stock_minimo': profile.$2},
            where: 'id = ? AND stock_actual = 0 AND stock_minimo = 0',
            whereArgs: [id],
          );
          omitidos++;
          continue;
        }
        final updated = await txn.update(
          'productos',
          {'stock_actual': profile.$1, 'stock_minimo': profile.$2},
          where: 'id = ? AND stock_actual = 0 AND stock_minimo = 0',
          whereArgs: [id],
        );
        if (updated != 1) {
          omitidos++;
          continue;
        }
        await _insertarMovimiento(
          txn,
          productoId: id,
          tipo: 'entrada',
          cantidad: profile.$1,
          anterior: 0,
          resultante: profile.$1,
          actor: actor,
          motivo: motivo,
        );
        await txn.rawUpdate(
          'UPDATE movimientos_inventario SET es_demo = 1 WHERE id = last_insert_rowid()',
        );
        inicializados++;
      }
      return ResultadoInicializacionDemo(
        inicializados: inicializados,
        omitidos: omitidos,
        movimientosCreados: inicializados,
      );
    });
  }

  (int, int) _perfilStockDemo(String categoria, int index) {
    if ((index + 1) % 13 == 0) return (0, 4);
    if ((index + 1) % 13 == 1) return (2, 5);
    if ((index + 1) % 13 == 2) return (4, 6);
    final base = switch (categoria) {
      'abarrotes' => 16,
      'bebidas' => 20,
      'lácteos' || 'lacteos' => 10,
      'snacks y galletas' => 12,
      'limpieza' => 8,
      'cuidado personal' => 7,
      _ => 6,
    };
    final quantity = base + ((index * 7) % 11);
    return (quantity, (quantity / 4).ceil());
  }

  Future<List<Producto>> obtenerProductos({
    String? busqueda,
    bool incluirInactivos = true,
  }) async {
    final productos = await CatalogoService.obtenerProductos(
      incluirInactivos: incluirInactivos,
    );
    final query = busqueda?.trim().toLowerCase() ?? '';
    if (query.isEmpty) return productos;
    return productos
        .where(
          (p) =>
              p.nombreCompleto.toLowerCase().contains(query) ||
              p.categoria.toLowerCase().contains(query) ||
              (p.codigoBarras ?? '').contains(query),
        )
        .toList();
  }

  Future<Producto> registrarEntrada({
    required String productoId,
    required int cantidad,
    String motivo = 'Ingreso de mercadería',
  }) => _registrar(
    productoId: productoId,
    tipo: 'entrada',
    cantidad: cantidad,
    motivo: motivo,
  );

  Future<Producto> registrarSalida({
    required String productoId,
    required int cantidad,
    required String motivo,
  }) => _registrar(
    productoId: productoId,
    tipo: 'salida_manual',
    cantidad: cantidad,
    motivo: motivo,
  );

  Future<Producto> ajustarStock({
    required String productoId,
    required int nuevoStock,
    required String motivo,
  }) async {
    if (nuevoStock < 0) {
      throw const InventarioException('El stock no puede ser negativo.');
    }
    if (centralSyncEnabled) {
      final (product, _) = await CentralApiService.instance.registrarMovimiento(
        productoId: productoId,
        tipo: 'adjustment',
        cantidad: nuevoStock,
        motivo: motivo,
        requestId: _requestId(),
      );
      await CatalogoService.guardarInstantaneaCentral(product);
      return product;
    }
    final db = await DatabaseService.instance.database;
    final actor = await _responsable();
    return db.transaction((txn) async {
      final rows = await txn.query(
        'productos',
        where: 'id = ?',
        whereArgs: [productoId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const InventarioException('No se encontró el producto.');
      }
      final row = rows.single;
      final anterior = (row['stock_actual'] as num).toInt();
      if (nuevoStock == anterior) {
        throw const InventarioException(
          'El stock ingresado es igual al actual.',
        );
      }
      final actualizados = await txn.update(
        'productos',
        {'stock_actual': nuevoStock},
        where: 'id = ? AND stock_actual = ?',
        whereArgs: [productoId, anterior],
      );
      if (actualizados != 1) {
        throw const InventarioException(
          'El stock cambió; vuelve a consultar e inténtalo otra vez.',
        );
      }
      await _insertarMovimiento(
        txn,
        productoId: productoId,
        tipo: 'ajuste',
        cantidad: (nuevoStock - anterior).abs(),
        anterior: anterior,
        resultante: nuevoStock,
        actor: actor,
        motivo: motivo,
      );
      return Producto.fromMap({...row, 'stock_actual': nuevoStock});
    });
  }

  Future<Producto> _registrar({
    required String productoId,
    required String tipo,
    required int cantidad,
    required String motivo,
  }) async {
    if (cantidad <= 0) {
      throw const InventarioException('La cantidad debe ser mayor que cero.');
    }
    if (tipo != 'entrada' && motivo.trim().isEmpty) {
      throw const InventarioException('Indica el motivo del movimiento.');
    }
    if (centralSyncEnabled) {
      final (product, _) = await CentralApiService.instance.registrarMovimiento(
        productoId: productoId,
        tipo: tipo == 'entrada' ? 'entry' : 'manual_exit',
        cantidad: cantidad,
        motivo: motivo,
        requestId: _requestId(),
      );
      await CatalogoService.guardarInstantaneaCentral(product);
      return product;
    }
    final db = await DatabaseService.instance.database;
    final actor = await _responsable();
    return db.transaction((txn) async {
      final rows = await txn.query(
        'productos',
        where: 'id = ?',
        whereArgs: [productoId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const InventarioException('No se encontró el producto.');
      }
      final row = rows.single;
      final anterior = (row['stock_actual'] as num).toInt();
      final resultante = tipo == 'entrada'
          ? anterior + cantidad
          : anterior - cantidad;
      if (resultante < 0) {
        throw InventarioException(
          'Stock insuficiente: hay $anterior unidades disponibles.',
        );
      }
      final actualizados = await txn.update(
        'productos',
        {'stock_actual': resultante},
        where: 'id = ? AND stock_actual = ?',
        whereArgs: [productoId, anterior],
      );
      if (actualizados != 1) {
        throw const InventarioException(
          'El stock cambió; vuelve a consultar e inténtalo otra vez.',
        );
      }
      await _insertarMovimiento(
        txn,
        productoId: productoId,
        tipo: tipo,
        cantidad: cantidad,
        anterior: anterior,
        resultante: resultante,
        actor: actor,
        motivo: motivo.trim(),
      );
      return Producto.fromMap({...row, 'stock_actual': resultante});
    });
  }

  Future<void> actualizarStockMinimo(String productoId, int stockMinimo) async {
    if (stockMinimo < 0) {
      throw const InventarioException('El mínimo no puede ser negativo.');
    }
    if (centralSyncEnabled) {
      final product = await CentralApiService.instance.obtenerProducto(
        productoId,
      );
      if (product == null) {
        throw const InventarioException('No se encontró el producto.');
      }
      final actualizado = await CentralApiService.instance.actualizarProducto(
        Producto(
          id: product.id,
          nombre: product.nombre,
          precioCentimos: product.precioCentimos,
          categoria: product.categoria,
          codigoBarras: product.codigoBarras,
          marca: product.marca,
          presentacion: product.presentacion,
          imagenPath: product.imagenPath,
          activo: product.activo,
          stockActual: product.stockActual,
          stockMinimo: stockMinimo,
        ),
      );
      await CatalogoService.guardarInstantaneaCentral(actualizado);
      return;
    }
    final db = await DatabaseService.instance.database;
    final cambios = await db.update(
      'productos',
      {'stock_minimo': stockMinimo},
      where: 'id = ?',
      whereArgs: [productoId],
    );
    if (cambios != 1) {
      throw const InventarioException('No se encontró el producto.');
    }
  }

  Future<List<MovimientoInventario>> obtenerMovimientos(
    String productoId,
  ) async {
    if (centralSyncEnabled) {
      try {
        return await CentralApiService.instance.obtenerMovimientos(
          productoId: productoId,
        );
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR') rethrow;
      }
    }
    final db = await DatabaseService.instance.database;
    final rows = await db.query(
      'movimientos_inventario',
      where: 'producto_id = ?',
      whereArgs: [productoId],
      orderBy: 'fecha DESC, id DESC',
    );
    return rows.map(MovimientoInventario.fromMap).toList();
  }

  String _requestId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${DateTime.now().millisecondsSinceEpoch}';

  Future<ResponsableInventario> _responsable() async {
    final provided = responsableProvider;
    if (provided != null) {
      final actor = await provided();
      if (actor == null) {
        throw const InventarioException('La sesión del responsable expiró.');
      }
      return actor;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const InventarioException(
        'Inicia sesión para registrar inventario.',
      );
    }
    return ResponsableInventario(
      uid: user.uid,
      nombre: user.displayName ?? user.email ?? user.uid,
    );
  }

  Future<void> _insertarMovimiento(
    DatabaseExecutor txn, {
    required String productoId,
    required String tipo,
    required int cantidad,
    required int anterior,
    required int resultante,
    required ResponsableInventario actor,
    required String motivo,
  }) async {
    await txn.insert('movimientos_inventario', {
      'producto_id': productoId,
      'tipo': tipo,
      'cantidad': cantidad,
      'stock_anterior': anterior,
      'stock_resultante': resultante,
      'fecha': DateTime.now().toUtc().toIso8601String(),
      'usuario_uid': actor.uid,
      'usuario_nombre': actor.nombre,
      'motivo': motivo,
      'es_demo': 0,
    }, conflictAlgorithm: ConflictAlgorithm.abort);
  }
}

class ResultadoInicializacionDemo {
  final int inicializados;
  final int omitidos;
  final int movimientosCreados;
  final int productosCreados;
  final bool yaInicializado;

  const ResultadoInicializacionDemo({
    required this.inicializados,
    required this.omitidos,
    this.movimientosCreados = 0,
    this.productosCreados = 0,
    this.yaInicializado = false,
  });
}

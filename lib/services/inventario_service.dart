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
      return CentralApiService.instance.obtenerMovimientos(
        productoId: productoId,
      );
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

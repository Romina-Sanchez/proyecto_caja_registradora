import 'package:sqflite/sqflite.dart';

import '../models/producto.dart';
import 'central_api_service.dart';
import 'database_service.dart';

class CatalogoService {
  static Future<List<Producto>> obtenerProductos({
    String? categoria,
    bool incluirInactivos = false,
  }) async {
    if (centralSyncEnabled) {
      try {
        final productos = await CentralApiService.instance.obtenerProductos(
          incluirInactivos: incluirInactivos,
        );
        await _actualizarCache(productos);
        final filtrados = categoria == null || categoria == 'Todas'
            ? productos
            : productos.where((p) => p.categoria == categoria).toList();
        return filtrados;
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR') rethrow;
        return obtenerProductosLocales(
          categoria: categoria,
          incluirInactivos: incluirInactivos,
        );
      }
    }
    return obtenerProductosLocales(
      categoria: categoria,
      incluirInactivos: incluirInactivos,
    );
  }

  static Future<List<Producto>> obtenerProductosLocales({
    String? categoria,
    bool incluirInactivos = false,
  }) async {
    final db = await DatabaseService.instance.database;

    final condiciones = <String>[];
    final argumentos = <Object?>[];

    if (!incluirInactivos) {
      condiciones.add('activo = 1');
    }

    if (categoria != null && categoria != 'Todas') {
      condiciones.add('categoria = ?');
      argumentos.add(categoria);
    }

    final registros = await db.query(
      'productos',
      where: condiciones.isEmpty ? null : condiciones.join(' AND '),
      whereArgs: argumentos.isEmpty ? null : argumentos,
      orderBy: 'categoria COLLATE NOCASE, nombre COLLATE NOCASE',
    );

    return registros.map(Producto.fromMap).toList();
  }

  static Future<List<String>> obtenerCategorias() async {
    if (centralSyncEnabled) {
      try {
        final productos = await CentralApiService.instance.obtenerProductos();
        await _actualizarCache(productos);
        return productos.map((p) => p.categoria).toSet().toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR') rethrow;
        final products = await obtenerProductosLocales();
        return products.map((p) => p.categoria).toSet().toList()..sort();
      }
    }
    final db = await DatabaseService.instance.database;

    final registros = await db.rawQuery('''
      SELECT DISTINCT categoria
      FROM productos
      WHERE activo = 1
      ORDER BY categoria COLLATE NOCASE
    ''');

    return registros.map((fila) => fila['categoria'] as String).toList();
  }

  static Future<List<Producto>> buscar(String texto) async {
    if (centralSyncEnabled) {
      try {
        final productos = await CentralApiService.instance.obtenerProductos();
        await _actualizarCache(productos);
        final termino = texto.trim().toLowerCase();
        return productos
            .where(
              (p) =>
                  p.nombreCompleto.toLowerCase().contains(termino) ||
                  p.categoria.toLowerCase().contains(termino) ||
                  p.presentacion.toLowerCase().contains(termino) ||
                  (p.codigoBarras ?? '').contains(termino),
            )
            .toList();
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR') rethrow;
        final query = texto.trim().toLowerCase();
        return (await obtenerProductosLocales())
            .where(
              (p) =>
                  p.nombreCompleto.toLowerCase().contains(query) ||
                  p.categoria.toLowerCase().contains(query) ||
                  p.presentacion.toLowerCase().contains(query) ||
                  (p.codigoBarras ?? '').contains(query),
            )
            .toList();
      }
    }
    final db = await DatabaseService.instance.database;
    final termino = '%${texto.trim()}%';

    final registros = await db.query(
      'productos',
      where: '''
        activo = 1 AND (
          nombre LIKE ? OR
          marca LIKE ? OR
          categoria LIKE ? OR
          presentacion LIKE ? OR
          codigo_barras LIKE ?
        )
      ''',
      whereArgs: [termino, termino, termino, termino, termino],
      orderBy: 'nombre COLLATE NOCASE',
    );

    return registros.map(Producto.fromMap).toList();
  }

  static Future<Producto?> obtenerPorId(String id) async {
    if (centralSyncEnabled) {
      try {
        final product = await CentralApiService.instance.obtenerProducto(id);
        if (product != null) await _actualizarCache([product]);
        return product;
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR') rethrow;
      }
    }
    final db = await DatabaseService.instance.database;

    final registros = await db.query(
      'productos',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (registros.isEmpty) return null;
    return Producto.fromMap(registros.first);
  }

  static Future<Producto?> obtenerActivoPorId(String id) async {
    if (centralSyncEnabled) {
      try {
        final product = await CentralApiService.instance.obtenerProducto(id);
        if (product != null && product.activo) {
          await _actualizarCache([product]);
          return product;
        }
        return null;
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR') rethrow;
      }
    }
    final db = await DatabaseService.instance.database;
    final registros = await db.query(
      'productos',
      where: 'id = ? AND activo = 1',
      whereArgs: [id],
      limit: 1,
    );
    if (registros.isEmpty) return null;
    return Producto.fromMap(registros.single);
  }

  static Future<Producto?> obtenerPorCodigoBarras(String codigo) async {
    if (centralSyncEnabled) {
      try {
        final products = await CentralApiService.instance.obtenerProductos();
        await _actualizarCache(products);
        for (final product in products) {
          if (product.codigoBarras == codigo) return product;
        }
        return null;
      } on CentralApiException catch (error) {
        if (error.code != 'NETWORK_ERROR') rethrow;
      }
    }
    final db = await DatabaseService.instance.database;

    final registros = await db.query(
      'productos',
      where: 'codigo_barras = ? AND activo = 1',
      whereArgs: [codigo],
      limit: 1,
    );

    if (registros.isEmpty) return null;
    return Producto.fromMap(registros.first);
  }

  static Future<void> guardarInstantaneaCentral(Producto producto) =>
      _actualizarCache([producto]);

  static Future<void> insertarProducto(Producto producto) async {
    final db = await DatabaseService.instance.database;
    final datos = producto.toMap()..['stock_actual'] = 0;

    final existente = await db.query(
      'productos',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [producto.id],
      limit: 1,
    );
    if (existente.isNotEmpty) {
      throw StateError('Ya existe un producto con el ID ${producto.id}.');
    }

    if (centralSyncEnabled) {
      await CentralApiService.instance.sincronizarCatalogo([producto]);
    }
    await db.insert(
      'productos',
      datos,
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  static Future<void> actualizarProducto(Producto producto) async {
    final db = await DatabaseService.instance.database;
    final datos = producto.toMap()..remove('stock_actual');

    if (centralSyncEnabled) {
      final central = await CentralApiService.instance.actualizarProducto(
        producto,
      );
      datos['stock_minimo'] = central.stockMinimo;
    }

    final filas = await db.update(
      'productos',
      datos,
      where: 'id = ?',
      whereArgs: [producto.id],
    );

    if (filas == 0) {
      throw StateError('No se encontró el producto ${producto.id}.');
    }
  }

  static Future<void> desactivarProducto(String id) async {
    final db = await DatabaseService.instance.database;

    if (centralSyncEnabled) {
      final product = await CentralApiService.instance.obtenerProducto(id);
      if (product == null) return;
      await CentralApiService.instance.actualizarProducto(
        Producto(
          id: product.id,
          nombre: product.nombre,
          precioCentimos: product.precioCentimos,
          categoria: product.categoria,
          codigoBarras: product.codigoBarras,
          marca: product.marca,
          presentacion: product.presentacion,
          imagenPath: product.imagenPath,
          activo: false,
          stockActual: product.stockActual,
          stockMinimo: product.stockMinimo,
        ),
      );
    }

    await db.update(
      'productos',
      {'activo': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> eliminarProducto(String id) async {
    if (centralSyncEnabled) {
      throw StateError(
        'El catálogo central no permite borrar productos; retíralos para conservar el historial.',
      );
    }
    final db = await DatabaseService.instance.database;

    await db.delete('productos', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> _actualizarCache(List<Producto> productos) async {
    if (productos.isEmpty) return;
    final db = await DatabaseService.instance.database;
    await db.transaction((txn) async {
      final pendingRows = await txn.rawQuery('''
        SELECT d.producto_id, SUM(d.cantidad) AS cantidad
        FROM detalles_venta d
        JOIN sincronizacion_ventas s ON s.venta_id=d.venta_id
        WHERE s.estado='pending'
        GROUP BY d.producto_id
      ''');
      final pendingByProduct = <String, int>{
        for (final row in pendingRows)
          row['producto_id'] as String: (row['cantidad'] as num).toInt(),
      };
      for (final product in productos) {
        final data = product.toMap();
        final localStock =
            (product.stockActual - (pendingByProduct[product.id] ?? 0)).clamp(
              0,
              product.stockActual,
            );
        data['stock_actual'] = localStock;
        final changed = await txn.update(
          'productos',
          data,
          where: 'id = ?',
          whereArgs: [product.id],
        );
        if (changed == 0) {
          await txn.insert(
            'productos',
            data,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
    });
  }

  // Compatibilidad temporal con el escáner actual.
  static const List<Producto> productos = [
    Producto(
      id: 'PROD001',
      nombre: 'Arroz',
      precioCentimos: 450,
      categoria: 'Abarrotes',
      marca: 'Genérico',
      presentacion: '1 kg',
    ),
    Producto(
      id: 'PROD002',
      nombre: 'Aceite vegetal',
      precioCentimos: 990,
      categoria: 'Abarrotes',
      marca: 'Primor',
      presentacion: '1 litro',
    ),
    Producto(
      id: 'PROD003',
      nombre: 'Detergente',
      precioCentimos: 790,
      categoria: 'Limpieza',
      marca: 'Bolívar',
      presentacion: '800 g',
    ),
    Producto(
      id: 'PROD004',
      nombre: 'Agua embotellada',
      precioCentimos: 250,
      categoria: 'Bebidas',
      marca: 'Genérico',
      presentacion: '625 ml',
    ),
    Producto(
      id: 'PROD005',
      nombre: 'Leche evaporada',
      precioCentimos: 420,
      categoria: 'Lácteos',
      marca: 'Gloria',
      presentacion: '400 g',
    ),
  ];

  static Producto? buscarPorId(String id) {
    for (final producto in productos) {
      if (producto.id == id) return producto;
    }
    return null;
  }
}

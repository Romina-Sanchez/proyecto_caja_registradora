import 'package:sqflite/sqflite.dart';

import '../models/producto.dart';
import 'database_service.dart';

class CatalogoService {
  static Future<List<Producto>> obtenerProductos({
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

  static Future<void> insertarProducto(Producto producto) async {
    final db = await DatabaseService.instance.database;
    final datos = producto.toMap()..['stock_actual'] = 0;

    await db.insert(
      'productos',
      datos,
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  static Future<void> actualizarProducto(Producto producto) async {
    final db = await DatabaseService.instance.database;
    final datos = producto.toMap()..remove('stock_actual');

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

    await db.update(
      'productos',
      {'activo': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> eliminarProducto(String id) async {
    final db = await DatabaseService.instance.database;

    await db.delete('productos', where: 'id = ?', whereArgs: [id]);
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

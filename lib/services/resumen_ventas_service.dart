import '../models/resumen_ventas.dart';
import 'database_service.dart';

class ResumenVentasService {
  Future<ResumenVentas> obtenerResumen({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final db = await DatabaseService.instance.database;
    final inicio = DateTime(
      desde.year,
      desde.month,
      desde.day,
    ).toUtc().toIso8601String();
    final fin = DateTime(
      hasta.year,
      hasta.month,
      hasta.day + 1,
    ).toUtc().toIso8601String();
    const whereVentas =
        "fecha >= ? AND fecha < ? AND estado = 'approved' AND estado_pago = 'approved'";
    final args = [inicio, fin];
    final totales = await db.rawQuery('''
      SELECT COALESCE(SUM(total_centimos), 0) AS total,
             COUNT(*) AS ventas
      FROM ventas WHERE $whereVentas
    ''', args);
    final unidades = await db.rawQuery('''
      SELECT COALESCE(SUM(d.cantidad), 0) AS unidades
      FROM detalles_venta d JOIN ventas v ON v.id = d.venta_id
      WHERE v.fecha >= ? AND v.fecha < ?
        AND v.estado = 'approved' AND v.estado_pago = 'approved'
    ''', args);
    final metodos = await db.rawQuery('''
      SELECT medio_pago AS etiqueta, COUNT(*) AS cantidad,
             SUM(total_centimos) AS importe
      FROM ventas WHERE $whereVentas GROUP BY medio_pago
      ORDER BY importe DESC
    ''', args);
    final productos = await db.rawQuery('''
      SELECT d.producto_nombre AS etiqueta, SUM(d.cantidad) AS cantidad,
             SUM(d.subtotal_centimos) AS importe
      FROM detalles_venta d JOIN ventas v ON v.id = d.venta_id
      WHERE v.fecha >= ? AND v.fecha < ?
        AND v.estado = 'approved' AND v.estado_pago = 'approved'
      GROUP BY d.producto_id, d.producto_nombre
      ORDER BY cantidad DESC, importe DESC LIMIT 5
    ''', args);
    final ventasDiarias = await db.query(
      'ventas',
      columns: ['fecha', 'total_centimos'],
      where: whereVentas,
      whereArgs: args,
      orderBy: 'fecha',
    );
    final acumuladoDiario = <String, Map<String, int>>{};
    for (final row in ventasDiarias) {
      final fecha = DateTime.parse(row['fecha'] as String).toLocal();
      final etiqueta =
          '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}-${fecha.day.toString().padLeft(2, '0')}';
      final acumulado = acumuladoDiario.putIfAbsent(
        etiqueta,
        () => {'cantidad': 0, 'importe': 0},
      );
      acumulado['cantidad'] = acumulado['cantidad']! + 1;
      acumulado['importe'] =
          acumulado['importe']! + (row['total_centimos'] as num).toInt();
    }
    final diaria = acumuladoDiario.entries
        .map(
          (entry) => DatoResumen(
            etiqueta: entry.key,
            cantidad: entry.value['cantidad']!,
            importeCentimos: entry.value['importe']!,
          ),
        )
        .toList();
    final categorias = await db.rawQuery('''
      SELECT CASE WHEN d.producto_categoria = ''
                  THEN COALESCE(p.categoria, 'Sin categoría')
                  ELSE d.producto_categoria END AS etiqueta,
             SUM(d.cantidad) AS cantidad,
             SUM(d.subtotal_centimos) AS importe
      FROM detalles_venta d JOIN ventas v ON v.id = d.venta_id
      LEFT JOIN productos p ON p.id = d.producto_id
      WHERE v.fecha >= ? AND v.fecha < ?
        AND v.estado = 'approved' AND v.estado_pago = 'approved'
      GROUP BY etiqueta ORDER BY cantidad DESC
    ''', args);
    final movimientos = await db.rawQuery('''
      SELECT COALESCE(p.nombre, m.producto_id) AS etiqueta,
             COUNT(m.id) AS cantidad, SUM(m.cantidad) AS importe
      FROM movimientos_inventario m
      LEFT JOIN productos p ON p.id = m.producto_id
      WHERE m.fecha >= ? AND m.fecha < ? AND m.es_demo = 0
      GROUP BY m.producto_id ORDER BY cantidad DESC, importe DESC LIMIT 5
    ''', args);
    final stock = await db.query(
      'productos',
      columns: ['nombre', 'stock_actual', 'stock_minimo'],
      where: 'activo = 1 AND (stock_actual = 0 OR (stock_minimo > 0 AND stock_actual <= stock_minimo))',
      orderBy: 'stock_actual ASC, nombre COLLATE NOCASE',
    );

    final totalRow = totales.single;
    return ResumenVentas(
      totalCentimos: (totalRow['total'] as num).toInt(),
      ventasCompletadas: (totalRow['ventas'] as num).toInt(),
      unidadesVendidas: (unidades.single['unidades'] as num).toInt(),
      porMedioPago: metodos.map(_dato).toList(),
      productosMasVendidos: productos.map(_dato).toList(),
      evolucionDiaria: diaria,
      unidadesPorCategoria: categorias.map(_dato).toList(),
      movimientosPorProducto: movimientos.map(_dato).toList(),
      stockBajo: stock
          .map(
            (row) => EstadoStockResumen(
              nombre: row['nombre'] as String,
              stockActual: (row['stock_actual'] as num).toInt(),
              stockMinimo: (row['stock_minimo'] as num).toInt(),
              agotado: (row['stock_actual'] as num).toInt() == 0,
            ),
          )
          .toList(),
    );
  }

  DatoResumen _dato(Map<String, Object?> row) => DatoResumen(
    etiqueta: row['etiqueta'] as String,
    cantidad: (row['cantidad'] as num?)?.toInt() ?? 0,
    importeCentimos: (row['importe'] as num?)?.toInt() ?? 0,
  );
}

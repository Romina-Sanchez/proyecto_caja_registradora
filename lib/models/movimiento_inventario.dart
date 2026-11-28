class MovimientoInventario {
  final int? id;
  final String productoId;
  final String tipo;
  final int cantidad;
  final int stockAnterior;
  final int stockResultante;
  final DateTime fecha;
  final String usuarioUid;
  final String usuarioNombre;
  final String motivo;
  final bool esDemo;

  const MovimientoInventario({
    this.id,
    required this.productoId,
    required this.tipo,
    required this.cantidad,
    required this.stockAnterior,
    required this.stockResultante,
    required this.fecha,
    required this.usuarioUid,
    required this.usuarioNombre,
    required this.motivo,
    this.esDemo = false,
  });

  factory MovimientoInventario.fromMap(Map<String, Object?> row) =>
      MovimientoInventario(
        id: (row['id'] as num?)?.toInt(),
        productoId: row['producto_id'] as String,
        tipo: row['tipo'] as String,
        cantidad: (row['cantidad'] as num).toInt(),
        stockAnterior: (row['stock_anterior'] as num).toInt(),
        stockResultante: (row['stock_resultante'] as num).toInt(),
        fecha: DateTime.parse(row['fecha'] as String),
        usuarioUid: row['usuario_uid'] as String,
        usuarioNombre: row['usuario_nombre'] as String,
        motivo: row['motivo'] as String? ?? '',
        esDemo: (row['es_demo'] as num?)?.toInt() == 1,
      );
}

class DetalleVenta {
  final String productoId;
  final String nombre;
  final String marca;
  final String presentacion;
  final String categoria;
  final int cantidad;
  final int precioUnitarioCentimos;
  final int subtotalCentimos;

  const DetalleVenta({
    required this.productoId,
    required this.nombre,
    required this.marca,
    required this.presentacion,
    this.categoria = '',
    required this.cantidad,
    required this.precioUnitarioCentimos,
    required this.subtotalCentimos,
  });

  String get nombreHistorico => [
    nombre,
    marca,
    presentacion,
  ].where((parte) => parte.isNotEmpty).join(' · ');

  Map<String, Object?> toMap(String ventaId) => {
    'venta_id': ventaId,
    'producto_id': productoId,
    'producto_nombre': nombre,
    'producto_marca': marca,
    'producto_presentacion': presentacion,
    'producto_categoria': categoria,
    'cantidad': cantidad,
    'precio_unitario_centimos': precioUnitarioCentimos,
    'subtotal_centimos': subtotalCentimos,
  };

  factory DetalleVenta.fromMap(Map<String, Object?> map) => DetalleVenta(
    productoId: map['producto_id'] as String,
    nombre: map['producto_nombre'] as String,
    marca: map['producto_marca'] as String? ?? '',
    presentacion: map['producto_presentacion'] as String? ?? '',
    categoria: map['producto_categoria'] as String? ?? '',
    cantidad: (map['cantidad'] as num).toInt(),
    precioUnitarioCentimos: (map['precio_unitario_centimos'] as num).toInt(),
    subtotalCentimos: (map['subtotal_centimos'] as num).toInt(),
  );
}

class Venta {
  final String id;
  final DateTime fecha;
  final String cajeroUid;
  final String? cajeroNombre;
  final int subtotalCentimos;
  final int totalCentimos;
  final String estado;
  final String medioPago;
  final int importeRecibidoCentimos;
  final int vueltoCentimos;
  final String estadoPago;
  final List<DetalleVenta> detalles;

  const Venta({
    required this.id,
    required this.fecha,
    required this.cajeroUid,
    this.cajeroNombre,
    required this.subtotalCentimos,
    required this.totalCentimos,
    required this.estado,
    required this.medioPago,
    required this.importeRecibidoCentimos,
    required this.vueltoCentimos,
    required this.estadoPago,
    this.detalles = const [],
  });

  factory Venta.fromMap(
    Map<String, Object?> venta, {
    List<DetalleVenta> detalles = const [],
  }) => Venta(
    id: venta['id'] as String,
    fecha: DateTime.parse(venta['fecha'] as String),
    cajeroUid: venta['cajero_uid'] as String,
    cajeroNombre: venta['cajero_nombre'] as String?,
    subtotalCentimos: (venta['subtotal_centimos'] as num).toInt(),
    totalCentimos: (venta['total_centimos'] as num).toInt(),
    estado: venta['estado'] as String,
    medioPago: venta['medio_pago'] as String,
    importeRecibidoCentimos: (venta['importe_recibido_centimos'] as num)
        .toInt(),
    vueltoCentimos: (venta['vuelto_centimos'] as num).toInt(),
    estadoPago: venta['estado_pago'] as String,
    detalles: detalles,
  );
}

class Producto {
  final String id;
  final String nombre;
  final int precioCentimos;
  final String categoria;
  final String? codigoBarras;
  final String marca;
  final String presentacion;
  final String? imagenPath;
  final bool activo;

  const Producto({
    required this.id,
    required this.nombre,
    required this.precioCentimos,
    required this.categoria,
    this.codigoBarras,
    this.marca = '',
    this.presentacion = '',
    this.imagenPath,
    this.activo = true,
  });

  double get precio => precioCentimos / 100.0;

  String get precioFormateado => 'S/ ${precio.toStringAsFixed(2)}';

  String get nombreCompleto {
    final partes = [
      nombre,
      if (marca.isNotEmpty) marca,
      if (presentacion.isNotEmpty) presentacion,
    ];
    return partes.join(' · ');
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'nombre': nombre,
    'precio_centimos': precioCentimos,
    'categoria': categoria,
    'codigo_barras': codigoBarras,
    'marca': marca,
    'presentacion': presentacion,
    'imagen_path': imagenPath,
    'activo': activo ? 1 : 0,
  };

  factory Producto.fromMap(Map<String, Object?> map) {
    return Producto(
      id: map['id'] as String,
      nombre: map['nombre'] as String,
      precioCentimos: (map['precio_centimos'] as num).toInt(),
      categoria: map['categoria'] as String,
      codigoBarras: map['codigo_barras'] as String?,
      marca: map['marca'] as String? ?? '',
      presentacion: map['presentacion'] as String? ?? '',
      imagenPath: map['imagen_path'] as String?,
      activo: (map['activo'] as num?)?.toInt() != 0,
    );
  }
}

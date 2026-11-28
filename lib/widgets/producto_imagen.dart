import 'package:flutter/material.dart';

import '../models/producto.dart';

/// Renderiza la imagen local o remota guardada en [Producto.imagenPath].
/// Si falta o no se puede cargar, muestra un icono adecuado a su categoría.
class ProductoImagen extends StatelessWidget {
  const ProductoImagen({
    required this.producto,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.borderRadius,
    super.key,
  });

  final Producto producto;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  IconData _iconoCategoria(String categoria) {
    return switch (categoria.toLowerCase()) {
      'bebidas' => Icons.local_drink_outlined,
      'lácteos' || 'lacteos' => Icons.egg_alt_outlined,
      'abarrotes' => Icons.shopping_basket_outlined,
      'snacks y galletas' || 'snacks' => Icons.cookie_outlined,
      'limpieza' => Icons.cleaning_services_outlined,
      'cuidado personal' => Icons.spa_outlined,
      'hogar' => Icons.home_outlined,
      'cocina' => Icons.kitchen_outlined,
      _ => Icons.inventory_2_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final ruta = producto.imagenPath?.trim();
    final Widget imagen;

    if (ruta == null || ruta.isEmpty) {
      imagen = _respaldo(colores);
    } else if (Uri.tryParse(ruta)?.scheme == 'https' ||
        Uri.tryParse(ruta)?.scheme == 'http') {
      imagen = Image.network(
        ruta,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => _respaldo(colores),
      );
    } else {
      imagen = Image.asset(
        ruta,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => _respaldo(colores),
      );
    }

    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: SizedBox(
        width: width,
        height: height,
        child: ColoredBox(
          color: colores.surfaceContainerHighest,
          child: imagen,
        ),
      ),
    );
  }

  Widget _respaldo(ColorScheme colores) => Center(
    child: Icon(
      _iconoCategoria(producto.categoria),
      size: width != null && width! < 64 ? 28 : 48,
      color: colores.onSurfaceVariant,
      semanticLabel: 'Sin imagen: ${producto.nombreCompleto}',
    ),
  );
}

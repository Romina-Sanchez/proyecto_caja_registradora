import 'producto.dart';

class ItemCompra {
  final Producto producto;
  int cantidad;

  ItemCompra({
    required this.producto,
    this.cantidad = 1,
  });

  int get subtotalCentimos {
    return producto.precioCentimos * cantidad;
  }

  double get subtotal {
    return subtotalCentimos / 100.0;
  }
}

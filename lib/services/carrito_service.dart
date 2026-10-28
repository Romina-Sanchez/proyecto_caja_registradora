import 'package:flutter/foundation.dart';

import '../models/producto.dart';
import '../models/item_compra.dart';

class CarritoService extends ChangeNotifier {
  final List<ItemCompra> _items = [];

  List<ItemCompra> get items => List.unmodifiable(_items);

  int get cantidadProductos {
    return _items.fold<int>(
      0,
      (total, item) => total + item.cantidad,
    );
  }

  int get totalCentimos {
    return _items.fold<int>(
      0,
      (total, item) => total + item.subtotalCentimos,
    );
  }

  double get total => totalCentimos / 100.0;

  String get totalFormateado {
    return 'S/ ${total.toStringAsFixed(2)}';
  }

  void agregarProducto(Producto producto) {
    final indice = _items.indexWhere(
      (item) => item.producto.id == producto.id,
    );

    if (indice >= 0) {
      _items[indice].cantidad++;
    } else {
      _items.add(ItemCompra(producto: producto));
    }

    notifyListeners();
  }

  void cambiarCantidad(String productoId, int cantidad) {
    final indice = _items.indexWhere(
      (item) => item.producto.id == productoId,
    );

    if (indice == -1) return;

    if (cantidad <= 0) {
      _items.removeAt(indice);
    } else {
      _items[indice].cantidad = cantidad;
    }

    notifyListeners();
  }

  void aumentarCantidad(String productoId) {
    final indice = _items.indexWhere(
      (item) => item.producto.id == productoId,
    );

    if (indice == -1) return;

    _items[indice].cantidad++;
    notifyListeners();
  }

  void reducirCantidad(String productoId) {
    final indice = _items.indexWhere(
      (item) => item.producto.id == productoId,
    );

    if (indice == -1) return;

    if (_items[indice].cantidad > 1) {
      _items[indice].cantidad--;
    } else {
      _items.removeAt(indice);
    }

    notifyListeners();
  }

  void eliminarProducto(String productoId) {
    _items.removeWhere(
      (item) => item.producto.id == productoId,
    );

    notifyListeners();
  }

  void vaciarCarrito() {
    _items.clear();
    notifyListeners();
  }
}

final CarritoService carritoService = CarritoService();

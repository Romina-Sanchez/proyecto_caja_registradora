import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/producto.dart';
import '../models/item_compra.dart';
import 'catalogo_service.dart';

typedef ProductoActivoLookup = Future<Producto?> Function(String id);

class CarritoService extends ChangeNotifier {
  CarritoService({ProductoActivoLookup? productoLookup})
    : _productoLookup = productoLookup ?? CatalogoService.obtenerActivoPorId;

  final List<ItemCompra> _items = [];
  final ProductoActivoLookup _productoLookup;
  Future<void> _colaOperaciones = Future<void>.value();

  List<ItemCompra> get items => List.unmodifiable(_items);

  int get cantidadProductos {
    return _items.fold<int>(0, (total, item) => total + item.cantidad);
  }

  int get totalCentimos {
    return _items.fold<int>(0, (total, item) => total + item.subtotalCentimos);
  }

  double get total => totalCentimos / 100.0;

  String get totalFormateado {
    return 'S/ ${total.toStringAsFixed(2)}';
  }

  Future<String?> agregarProducto(Producto producto) =>
      agregarCantidades({producto.id: 1});

  /// Valida todos los productos desde SQLite antes de modificar el carrito.
  /// Es todo-o-nada para evitar selecciones parciales desde el escáner.
  Future<String?> agregarCantidades(
    Map<String, int> cantidades,
  ) => _serializar(() async {
    final productosActualizados = <String, Producto>{};
    for (final entry in cantidades.entries) {
      if (entry.value <= 0) {
        return 'La cantidad solicitada no es válida.';
      }
      final producto = await _productoLookup(entry.key);
      if (producto == null) {
        return 'El producto ya no está activo en el catálogo.';
      }
      final cantidadActual = _cantidadEnCarrito(entry.key);
      final solicitada = cantidadActual + entry.value;
      if (solicitada > producto.stockActual) {
        if (producto.agotado) {
          return '${producto.nombreCompleto} está agotado.';
        }
        return 'Solo quedan ${producto.stockActual} unidades de ${producto.nombreCompleto}; en el carrito hay $cantidadActual.';
      }
      productosActualizados[entry.key] = producto;
    }
    for (final entry in cantidades.entries) {
      final producto = productosActualizados[entry.key]!;
      final indice = _items.indexWhere((item) => item.producto.id == entry.key);
      if (indice >= 0) {
        _items[indice].cantidad += entry.value;
      } else {
        _items.add(ItemCompra(producto: producto, cantidad: entry.value));
      }
    }
    notifyListeners();
    return null;
  });

  Future<String?> cambiarCantidad(String productoId, int cantidad) async {
    final indice = _items.indexWhere((item) => item.producto.id == productoId);

    if (indice == -1) return null;

    if (cantidad <= 0) {
      _items.removeAt(indice);
      notifyListeners();
      return null;
    }
    if (cantidad <= _items[indice].cantidad) {
      _items[indice].cantidad = cantidad;
      notifyListeners();
      return null;
    }
    final adicional = cantidad - _items[indice].cantidad;
    return agregarCantidades({productoId: adicional});
  }

  Future<String?> aumentarCantidad(String productoId) =>
      agregarCantidades({productoId: 1});

  int _cantidadEnCarrito(String productoId) {
    final index = _items.indexWhere((item) => item.producto.id == productoId);
    return index < 0 ? 0 : _items[index].cantidad;
  }

  Future<T> _serializar<T>(Future<T> Function() accion) {
    final completion = Completer<T>();
    _colaOperaciones = _colaOperaciones.then((_) async {
      try {
        completion.complete(await accion());
      } catch (error, stackTrace) {
        completion.completeError(error, stackTrace);
      }
    });
    return completion.future;
  }

  void reducirCantidad(String productoId) {
    final indice = _items.indexWhere((item) => item.producto.id == productoId);

    if (indice == -1) return;

    if (_items[indice].cantidad > 1) {
      _items[indice].cantidad--;
    } else {
      _items.removeAt(indice);
    }

    notifyListeners();
  }

  void eliminarProducto(String productoId) {
    _items.removeWhere((item) => item.producto.id == productoId);

    notifyListeners();
  }

  void vaciarCarrito() {
    _items.clear();
    notifyListeners();
  }
}

final CarritoService carritoService = CarritoService();

import 'dart:convert';

import 'package:caja_registradora/models/item_compra.dart';
import 'package:caja_registradora/models/producto.dart';
import 'package:caja_registradora/models/venta.dart';
import 'package:caja_registradora/services/carrito_service.dart';
import 'package:caja_registradora/services/ventas_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

ItemCompra _item({int price = 450, int quantity = 2}) => ItemCompra(
  producto: Producto(
    id: 'p1',
    nombre: 'Leche',
    marca: 'Gloria',
    presentacion: '400 g',
    categoria: 'Lácteos',
    precioCentimos: price,
  ),
  cantidad: quantity,
);

VentasService _service(
  http.Client client, {
  Future<Venta> Function(List<ItemCompra>, RespuestaCobro, CajeroSesion)?
  persist,
}) => VentasService(
  client: client,
  baseUrl: 'https://test.invalid',
  cashierProvider: () async => const CajeroSesion(
    uid: 'uid-1',
    nombre: 'Cajero de prueba',
    token: 'firebase-token',
  ),
  persistor:
      persist ??
      (items, payment, cashier) async => Venta(
        id: payment.operacionId,
        fecha: payment.fecha,
        cajeroUid: cashier.uid,
        cajeroNombre: cashier.nombre,
        subtotalCentimos: payment.totalCentimos,
        totalCentimos: payment.totalCentimos,
        estado: 'approved',
        medioPago: payment.medioPago,
        importeRecibidoCentimos: payment.importeRecibidoCentimos,
        vueltoCentimos: payment.vueltoCentimos,
        estadoPago: 'approved',
        detalles: items
            .map(
              (item) => DetalleVenta(
                productoId: item.producto.id,
                nombre: item.producto.nombre,
                marca: item.producto.marca,
                presentacion: item.producto.presentacion,
                cantidad: item.cantidad,
                precioUnitarioCentimos: item.producto.precioCentimos,
                subtotalCentimos: item.subtotalCentimos,
              ),
            )
            .toList(),
      ),
);

Map<String, Object?> _approved({int total = 900}) => {
  'ok': true,
  'duplicate': false,
  'data': {
    'operationId': 'op-12345678',
    'status': 'approved',
    'method': 'cash',
    'totalCents': total,
    'amountReceivedCents': 1000,
    'changeCents': 100,
    'cashierUid': 'uid-1',
    'createdAt': DateTime.utc(2025).toIso8601String(),
    'simulated': false,
  },
};

void main() {
  test('subtotal y vuelto se calculan en céntimos', () {
    expect(
      VentasService.subtotalCentimos([_item(), _item(price: 125, quantity: 1)]),
      1025,
    );
    expect(VentasService.vueltoCentimos(1200, 1025), 175);
    expect(
      () => VentasService.vueltoCentimos(100, 101),
      throwsA(isA<VentasException>()),
    );
  });

  test(
    'error de conexión permite guardar el cobro simulado localmente',
    () async {
      final carrito = CarritoService(
        productoLookup: (id) async => Producto(
          id: id,
          nombre: 'Leche',
          marca: 'Gloria',
          presentacion: '400 g',
          categoria: 'Lácteos',
          precioCentimos: 450,
          stockActual: 10,
        ),
      );
      await carrito.agregarProducto(_item().producto);
      final service = _service(
        MockClient((_) async => throw StateError('sin conexión')),
      );
      final result = await service.cobrar(
        items: carrito.items,
        medioPago: 'cash',
        importeRecibidoCentimos: 1000,
      );
      expect(result.aprobada, isTrue);
      expect(result.cobro.simulado, isTrue);
      expect(result.venta, isNotNull);
      expect(carrito.items, hasLength(1));
      carrito.dispose();
      service.close();
    },
  );

  test(
    'solo una respuesta aprobada genera venta y conserva el precio histórico',
    () async {
      Venta? saved;
      final service = _service(
        MockClient((_) async => http.Response(jsonEncode(_approved()), 200)),
        persist: (items, payment, cashier) async {
          saved = Venta(
            id: payment.operacionId,
            fecha: payment.fecha,
            cajeroUid: cashier.uid,
            subtotalCentimos: payment.totalCentimos,
            totalCentimos: payment.totalCentimos,
            estado: 'approved',
            medioPago: payment.medioPago,
            importeRecibidoCentimos: payment.importeRecibidoCentimos,
            vueltoCentimos: payment.vueltoCentimos,
            estadoPago: 'approved',
            detalles: items
                .map(
                  (item) => DetalleVenta(
                    productoId: item.producto.id,
                    nombre: item.producto.nombre,
                    marca: item.producto.marca,
                    presentacion: item.producto.presentacion,
                    cantidad: item.cantidad,
                    precioUnitarioCentimos: item.producto.precioCentimos,
                    subtotalCentimos: item.subtotalCentimos,
                  ),
                )
                .toList(),
          );
          return saved!;
        },
      );
      final item = _item();
      final result = await service.cobrar(
        items: [item],
        medioPago: 'cash',
        importeRecibidoCentimos: 1000,
      );
      expect(result.aprobada, isTrue);
      expect(saved!.detalles.single.precioUnitarioCentimos, 450);
      expect(saved!.detalles.single.subtotalCentimos, 900);
      expect(saved!.detalles.single.nombreHistorico, 'Leche · Gloria · 400 g');
      service.close();
    },
  );

  test('rechazo de la API no guarda una venta', () async {
    var saved = false;
    final body = _approved()
      ..['data'] = {
        ...(_approved()['data'] as Map<String, Object?>),
        'status': 'rejected',
      };
    final service = _service(
      MockClient((_) async => http.Response(jsonEncode(body), 200)),
      persist: (items, payment, cashier) async {
        saved = true;
        throw StateError('no debe persistir');
      },
    );
    final result = await service.cobrar(
      items: [_item()],
      medioPago: 'cash',
      importeRecibidoCentimos: 1000,
    );
    expect(result.aprobada, isFalse);
    expect(result.venta, isNull);
    expect(saved, isFalse);
    service.close();
  });

  test('un reintento idéntico conserva la clave de idempotencia', () async {
    final keys = <String>[];
    var calls = 0;
    final service = _service(
      MockClient((request) async {
        keys.add(request.headers['idempotency-key']!);
        calls++;
        if (calls == 1) {
          return http.Response(
            '{"ok":false,"error":{"message":"fallo temporal"}}',
            503,
          );
        }
        return http.Response(jsonEncode(_approved()), 200);
      }),
    );
    await expectLater(
      service.cobrar(
        items: [_item()],
        medioPago: 'cash',
        importeRecibidoCentimos: 1000,
      ),
      throwsA(isA<VentasException>()),
    );
    final result = await service.cobrar(
      items: [_item()],
      medioPago: 'cash',
      importeRecibidoCentimos: 1000,
    );
    expect(result.aprobada, isTrue);
    expect(keys, hasLength(2));
    expect(keys.first, keys.last);
    service.close();
  });
}

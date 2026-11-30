import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:caja_registradora/models/producto.dart';
import 'package:caja_registradora/services/gemini_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const product = Producto(
    id: 'PROD027',
    nombre: 'Gaseosa cola',
    marca: 'Coca-Cola',
    presentacion: '500 ml',
    categoria: 'Bebidas',
    precioCentimos: 500,
  );

  test('envía foto y catálogo al backend con el token Firebase y sin clave de proveedor', () async {
    late http.Request sent;
    final client = MockClient((request) async {
      sent = request;
      return http.Response(
        jsonEncode({
          'ok': true,
          'data': {
            'status': 'MATCH',
            'matched_product_ids': ['PROD027'],
            'ambiguous_candidates': [],
            'confidence': 0.9,
            'detected_description': 'Envase identificado.',
          },
        }),
        200,
      );
    });
    final service = GeminiService(
      client: client,
      apiBaseUrl: 'http://192.168.1.20:3000/',
      idTokenProvider: () async => 'firebase-id-token',
    );
    addTearDown(service.dispose);

    final result = await service.identificarProductos(
      bytesFoto: Uint8List.fromList([1, 2, 3]),
      catalogo: const [product],
      objetosDetectados: 1,
    );

    expect(sent.url.toString(), 'http://192.168.1.20:3000/api/recognition/products');
    expect(sent.headers['authorization'], 'Bearer firebase-id-token');
    expect(sent.headers.containsKey('x-goog-api-key'), isFalse);
    expect(sent.body, isNot(contains('GEMINI_API_KEY')));
    expect(jsonDecode(sent.body)['imageBase64'], 'AQID');
    expect(result.matchedProductIds, ['PROD027']);
  });

  test('reporta cuando el servidor no tiene configuración Gemini', () async {
    final service = GeminiService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'ok': false,
            'error': {
              'code': 'GEMINI_UNAVAILABLE',
              'message': 'El reconocimiento visual no está configurado en el servidor.',
            },
          }),
          503,
        ),
      ),
      apiBaseUrl: 'http://localhost:3000',
      idTokenProvider: () async => 'firebase-id-token',
    );
    addTearDown(service.dispose);

    expect(
      () => service.identificarProductos(
        bytesFoto: Uint8List.fromList([1]),
        catalogo: const [product],
        objetosDetectados: 0,
      ),
      throwsA(isA<HttpException>()),
    );
  });

  test('no envía una fotografía sin sesión Firebase', () async {
    var requests = 0;
    final service = GeminiService(
      client: MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
      apiBaseUrl: 'http://localhost:3000',
      idTokenProvider: () async => null,
    );
    addTearDown(service.dispose);

    await expectLater(
      service.identificarProductos(
        bytesFoto: Uint8List.fromList([1]),
        catalogo: const [product],
        objetosDetectados: 0,
      ),
      throwsA(isA<StateError>()),
    );
    expect(requests, 0);
  });
}

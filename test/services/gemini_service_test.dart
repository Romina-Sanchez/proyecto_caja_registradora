import 'dart:convert';
import 'dart:typed_data';

import 'package:caja_registradora/models/producto.dart';
import 'package:caja_registradora/services/gemini_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const product = Producto(id: 'PROD027', nombre: 'Gaseosa cola', marca: 'Coca-Cola',
    presentacion: '500 ml', categoria: 'Bebidas', precioCentimos: 500);
  test('envía a la función la foto y catálogo sin credencial de Gemini', () async {
    Map<String, Object?>? sent;
    final service = GeminiService(recognitionProvider: (body) async {
      sent = body;
      return {'status':'MATCH','matched_product_ids':['PROD027'],'ambiguous_candidates':[],
        'confidence':0.9,'detected_description':'Envase identificado.'};
    });
    final result = await service.identificarProductos(bytesFoto: Uint8List.fromList([1,2,3]),
      catalogo: const [product], objetosDetectados: 1);
    expect(sent!['imageBase64'], base64Encode([1,2,3]));
    expect(sent!.containsKey('apiKey'), isFalse);
    expect((sent!['products'] as List).single['id'], 'PROD027');
    expect(result.matchedProductIds, ['PROD027']);
  });

  test('rechaza una imagen mayor de 3 MiB antes de invocar la función', () async {
    var calls = 0;
    final service = GeminiService(recognitionProvider: (_) async { calls++; return {}; });
    expect(() => service.identificarProductos(bytesFoto: Uint8List(3*1024*1024+1),
      catalogo: const [product], objetosDetectados: 0), throwsA(isA<FormatException>()));
    expect(calls, 0);
  });
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_ai/firebase_ai.dart';

import '../models/producto.dart';
import '../models/scan_result.dart';

const _maxImageBytes = 3 * 1024 * 1024;
const _modelName = String.fromEnvironment(
  'GEMINI_MODEL',
  defaultValue: 'gemini-3.5-flash-lite',
);

class GeminiService {
  GeminiService({this._recognitionProvider});

  final Future<Map<String, dynamic>> Function(Map<String, Object?>)?
  _recognitionProvider;

  Future<ScanResult> identificarProductos({
    required Uint8List bytesFoto,
    required List<Producto> catalogo,
    required int objetosDetectados,
  }) async {
    if (catalogo.isEmpty) {
      return const ScanResult(
        status: ScanStatus.notFound,
        detectedDescription: 'El catálogo no tiene productos activos.',
      );
    }
    if (bytesFoto.isEmpty || bytesFoto.length > _maxImageBytes) {
      throw const FormatException(
        'La fotografía está vacía o supera el máximo de 3 MiB.',
      );
    }

    final productRows = catalogo
        .map(
          (p) => {
            'id': p.id,
            'name': p.nombre,
            'brand': p.marca,
            'presentation': p.presentacion,
            'category': p.categoria,
          },
        )
        .toList(growable: false);
    final prompt =
        '''
Eres un asistente visual para una caja registradora. Compara los productos físicos claramente visibles en la fotografía con este catálogo.
Usa el texto y logotipo legibles, tipo de producto, sabor y presentación; no confundas marcas por compartir colores.
ML Kit detectó $objetosDetectados objeto(s), pero ese dato solo orienta el análisis.
Devuelve únicamente IDs existentes literalmente en el catálogo. No inventes identificadores ni precios.
matched_product_ids puede repetir un ID solo si se ven varias unidades del mismo producto.
ambiguous_candidates contiene alternativas visibles que no puedas identificar con seguridad. No las incluyas en matched_product_ids.
Responde únicamente JSON válido con este formato: {"status":"MATCH|AMBIGUOUS|NOT_FOUND","matched_product_ids":["id"],"ambiguous_candidates":["id"],"confidence":0.0,"detected_description":"descripción breve"}.

Catálogo:
${jsonEncode(productRows)}
''';

    final injected = _recognitionProvider;
    final Map<String, dynamic> result;
    if (injected != null) {
      result = await injected({
        'mimeType': 'image/jpeg',
        'imageBase64': base64Encode(bytesFoto),
        'objectsDetected': objetosDetectados,
        'products': productRows,
      });
    } else {
      final model = FirebaseAI.googleAI().generativeModel(
        model: _modelName,
        generationConfig: GenerationConfig(
          responseMimeType: 'application/json',
          temperature: 0.1,
          maxOutputTokens: 2048,
        ),
      );
      final response = await model.generateContent([
        Content.multi([
          TextPart(prompt),
          InlineDataPart('image/jpeg', bytesFoto),
        ]),
      ]);
      final text = response.text?.trim();
      if (text == null || text.isEmpty) {
        throw StateError(
          'Gemini no devolvió una respuesta. Inténtalo otra vez.',
        );
      }
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        throw const FormatException('Gemini devolvió una respuesta inválida.');
      }
      result = Map<String, dynamic>.from(decoded);
    }

    final allowed = catalogo.map((p) => p.id).toSet();
    final rawMatches = result['matched_product_ids'];
    final rawAlternatives = result['ambiguous_candidates'];
    result['matched_product_ids'] = rawMatches is List
        ? rawMatches.whereType<String>().where(allowed.contains).toList()
        : <String>[];
    result['ambiguous_candidates'] = rawAlternatives is List
        ? rawAlternatives
              .whereType<String>()
              .where(allowed.contains)
              .toSet()
              .toList()
        : <String>[];
    return ScanResult.fromJson(result);
  }

  void dispose() {}
}

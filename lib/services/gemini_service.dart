import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/producto.dart';
import '../models/scan_result.dart';

class GeminiService {
  static const _apiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const _model = String.fromEnvironment(
    'GEMINI_MODEL',
    defaultValue: 'gemini-3.5-flash-lite',
  );

  final http.Client _client;

  GeminiService({http.Client? client}) : _client = client ?? http.Client();

  Future<ScanResult> identificarProductos({
    required Uint8List bytesFoto,
    required List<Producto> catalogo,
    required int objetosDetectados,
  }) async {
    if (_apiKey.trim().isEmpty) {
      throw StateError(
        'Configura GEMINI_API_KEY al iniciar la aplicación. Consulta README.md.',
      );
    }
    if (catalogo.isEmpty) {
      return const ScanResult(
        status: ScanStatus.notFound,
        detectedDescription: 'El catálogo no tiene productos activos.',
      );
    }
    if (bytesFoto.isEmpty) {
      throw const FormatException('La fotografía está vacía.');
    }

    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$_model:generateContent',
    );
    final productosParaGemini = catalogo
        .map(
          (producto) => {
            'id': producto.id,
            'nombre': producto.nombre,
            'marca': producto.marca,
            'presentacion': producto.presentacion,
            'categoria': producto.categoria,
          },
        )
        .toList(growable: false);

    final prompt =
        '''
Eres un asistente visual para una caja registradora. Analiza la fotografía y
compara cada producto físico claramente visible con el catálogo incluido abajo.
Usa el texto y logotipo legibles, tipo de producto, sabor y presentación; no
elijas una marca distinta por compartir color o categoría. ML Kit detectó
$objetosDetectados objeto(s), pero ese dato solo orienta el análisis.

Devuelve únicamente los IDs que existan literalmente en el catálogo. No inventes
identificadores ni precios. matched_product_ids contiene coincidencias seguras
y puede repetir un ID solo cuando se vean varias unidades físicas del mismo
producto. ambiguous_candidates contiene únicamente alternativas del catálogo
para productos visibles que no puedas identificar con seguridad; no las incluyas
en matched_product_ids. Si hay coincidencias seguras y ambiguas, informa MATCH y
devuelve ambas listas. Usa AMBIGUOUS si solo hay alternativas, o NOT_FOUND si no
hay coincidencias ni alternativas. confidence es un número entre 0 y 1 y
detected_description una descripción breve de lo que se alcanza a leer.

Catálogo disponible:
${jsonEncode(productosParaGemini)}
''';

    final schema = {
      'type': 'OBJECT',
      'properties': {
        'status': {
          'type': 'STRING',
          'enum': ['MATCH', 'AMBIGUOUS', 'NOT_FOUND'],
        },
        'matched_product_ids': {
          'type': 'ARRAY',
          'items': {'type': 'STRING'},
        },
        'ambiguous_candidates': {
          'type': 'ARRAY',
          'items': {'type': 'STRING'},
        },
        'confidence': {'type': 'NUMBER'},
        'detected_description': {'type': 'STRING'},
      },
      'required': [
        'status',
        'matched_product_ids',
        'ambiguous_candidates',
        'confidence',
        'detected_description',
      ],
    };

    final response = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': _apiKey.trim(),
          },
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt},
                  {
                    'inline_data': {
                      'mime_type': 'image/jpeg',
                      'data': base64Encode(bytesFoto),
                    },
                  },
                ],
              },
            ],
            'generationConfig': {
              'responseMimeType': 'application/json',
              'responseSchema': schema,
              'temperature': 0.1,
              'maxOutputTokens': 2048,
            },
          }),
        )
        .timeout(const Duration(seconds: 40));

    final decoded = _decodeMap(response.body, 'respuesta HTTP');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = decoded['error'];
      final message = error is Map && error['message'] is String
          ? error['message'] as String
          : 'Gemini respondió HTTP ${response.statusCode}.';
      throw HttpException(message, uri: uri);
    }

    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty || candidates.first is! Map) {
      throw const FormatException('Gemini no devolvió resultados.');
    }
    final candidate = Map<String, dynamic>.from(candidates.first as Map);
    final content = candidate['content'];
    final parts = content is Map ? content['parts'] : null;
    if (parts is! List) {
      throw const FormatException('La respuesta de Gemini no contiene texto.');
    }
    final textParts = parts
        .whereType<Map>()
        .map((part) => part['text'])
        .whereType<String>()
        .toList();
    if (textParts.isEmpty) {
      throw const FormatException('La respuesta de Gemini no contiene JSON.');
    }

    final resultMap = _decodeMap(textParts.join('\n'), 'resultado del modelo');
    return ScanResult.fromJson(resultMap);
  }

  Map<String, dynamic> _decodeMap(String text, String source) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      rethrow;
    } catch (_) {
      // Se convierte abajo en un error de formato entendible.
    }
    throw FormatException('No se pudo interpretar el JSON de $source.');
  }

  void dispose() => _client.close();
}

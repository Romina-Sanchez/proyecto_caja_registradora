import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../models/producto.dart';
import '../models/scan_result.dart';
import 'central_api_service.dart';

const geminiApiBaseUrl = String.fromEnvironment(
  'GEMINI_API_URL',
  defaultValue: centralApiBaseUrl,
);
const _maxImageBytes = 3 * 1024 * 1024;

Future<String?> _firebaseIdToken() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return null;
  return user.getIdToken();
}

class GeminiService {
  GeminiService({
    http.Client? client,
    Future<String?> Function()? idTokenProvider,
    String? apiBaseUrl,
  }) : _client = client ?? http.Client(),
       _idTokenProvider = idTokenProvider ?? _firebaseIdToken,
       _apiBaseUrl = (apiBaseUrl ?? geminiApiBaseUrl).replaceFirst(
         RegExp(r'/$'),
         '',
       );

  final http.Client _client;
  final Future<String?> Function() _idTokenProvider;
  final String _apiBaseUrl;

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
    final token = await _idTokenProvider();
    if (token == null || token.isEmpty) {
      throw StateError('Inicia sesión para usar el reconocimiento visual.');
    }

    final uri = Uri.parse('$_apiBaseUrl/api/recognition/products');
    final response = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'mimeType': 'image/jpeg',
            'imageBase64': base64Encode(bytesFoto),
            'objectsDetected': objetosDetectados,
            'products': catalogo
                .map(
                  (product) => {
                    'id': product.id,
                    'name': product.nombre,
                    'brand': product.marca,
                    'presentation': product.presentacion,
                    'category': product.categoria,
                  },
                )
                .toList(growable: false),
          }),
        )
        .timeout(const Duration(seconds: 45));

    final decoded = _decodeMap(response.body);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        decoded['ok'] != true) {
      final error = decoded['error'];
      final message =
          error is Map && error['message'] is String
              ? error['message'] as String
              : 'No se pudo completar el reconocimiento visual.';
      throw HttpException(message, uri: uri);
    }
    final data = decoded['data'];
    if (data is! Map) {
      throw const FormatException(
        'El backend devolvió una respuesta de reconocimiento inválida.',
      );
    }
    return ScanResult.fromJson(Map<String, dynamic>.from(data));
  }

  Map<String, dynamic> _decodeMap(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      rethrow;
    } catch (_) {
      // Se convierte abajo en un error entendible.
    }
    throw const FormatException('El backend devolvió una respuesta inválida.');
  }

  void dispose() => _client.close();
}

import 'dart:typed_data';

import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

import '../models/producto.dart';
import '../models/scan_result.dart';
import 'catalogo_service.dart';
import 'gemini_service.dart';

class ResultadoReconocimiento {
  final ScanResult resultado;
  final List<Producto> coincidencias;
  final List<Producto> alternativas;
  final int objetosDetectados;

  const ResultadoReconocimiento({
    required this.resultado,
    required this.coincidencias,
    required this.alternativas,
    required this.objetosDetectados,
  });
}

/// ML Kit detecta objetos en la foto fija; Gemini los compara con SQLite.
class ReconocimientoService {
  final GeminiService _gemini;
  final ObjectDetector _detector;

  ReconocimientoService({GeminiService? gemini})
    : _gemini = gemini ?? GeminiService(),
      _detector = ObjectDetector(
        options: ObjectDetectorOptions(
          mode: DetectionMode.single,
          classifyObjects: false,
          multipleObjects: true,
        ),
      );

  Future<ResultadoReconocimiento> analizarFotografia({
    required String rutaFoto,
    required Uint8List bytesFoto,
  }) async {
    final catalogo = (await CatalogoService.obtenerProductos())
        .where((producto) => producto.activo)
        .toList(growable: false);

    if (catalogo.isEmpty) {
      const resultado = ScanResult(
        status: ScanStatus.notFound,
        detectedDescription: 'No hay productos activos en el catálogo local.',
      );
      return const ResultadoReconocimiento(
        resultado: resultado,
        coincidencias: [],
        alternativas: [],
        objetosDetectados: 0,
      );
    }

    var objetosDetectados = 0;
    try {
      final detecciones = await _detector.processImage(
        InputImage.fromFilePath(rutaFoto),
      );
      objetosDetectados = detecciones.length;
    } catch (_) {
      // El detector local puede no estar disponible en algunos dispositivos;
      // el análisis de la foto continúa con Gemini y el catálogo de SQLite.
    }

    final respuesta = await _gemini.identificarProductos(
      bytesFoto: bytesFoto,
      catalogo: catalogo,
      objetosDetectados: objetosDetectados,
    );
    final productosPorId = {
      for (final producto in catalogo) producto.id: producto,
    };

    // Filtra cada ID contra SQLite sin usar el conteo de ML Kit como límite.
    // La lista conserva IDs repetidos para representar varias unidades visibles.
    final idsValidados = respuesta.matchedProductIds
        .where(productosPorId.containsKey)
        .toList(growable: false);

    final idsAlternativos = respuesta.ambiguousCandidates
        .where(productosPorId.containsKey)
        .toSet()
        .toList(growable: false);
    final resultado = respuesta.withValidatedIds(
      matches: idsValidados,
      candidates: idsAlternativos,
    );

    return ResultadoReconocimiento(
      resultado: resultado,
      coincidencias: idsValidados
          .map((id) => productosPorId[id]!)
          .toList(growable: false),
      alternativas: idsAlternativos
          .map((id) => productosPorId[id]!)
          .toList(growable: false),
      objetosDetectados: objetosDetectados,
    );
  }

  Future<void> dispose() async {
    await _detector.close();
    _gemini.dispose();
  }
}

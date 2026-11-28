enum ScanStatus { match, ambiguous, notFound }

/// Respuesta validada del modelo. Los identificadores aún deben comprobarse
/// contra el catálogo local antes de usarse.
class ScanResult {
  final ScanStatus status;
  final List<String> matchedProductIds;
  final List<String> ambiguousCandidates;
  final double confidence;
  final String detectedDescription;

  const ScanResult({
    required this.status,
    this.matchedProductIds = const [],
    this.ambiguousCandidates = const [],
    this.confidence = 0,
    this.detectedDescription = '',
  });

  factory ScanResult.fromJson(Map<String, dynamic> json) {
    final ids = _readIds(json['matched_product_ids']);
    final candidates = _readIds(
      json['ambiguous_candidates'] ?? json['candidates'],
    );
    final rawStatus = json['status'];
    final status = switch (rawStatus is String
        ? rawStatus.toUpperCase()
        : null) {
      'MATCH' => ScanStatus.match,
      'AMBIGUOUS' => ScanStatus.ambiguous,
      _ => ScanStatus.notFound,
    };
    final rawConfidence = json['confidence'];
    final confidence = rawConfidence is num
        ? rawConfidence.toDouble().clamp(0.0, 1.0).toDouble()
        : 0.0;
    final description = json['detected_description'] ?? json['detected_label'];

    return ScanResult(
      status: status,
      matchedProductIds: ids,
      ambiguousCandidates: candidates,
      confidence: confidence,
      detectedDescription: description is String ? description.trim() : '',
    );
  }

  static List<String> _readIds(Object? raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<String>()
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
  }

  ScanResult withValidatedIds({
    required List<String> matches,
    required List<String> candidates,
  }) {
    final validatedStatus = matches.isNotEmpty
        ? ScanStatus.match
        : candidates.isNotEmpty
        ? ScanStatus.ambiguous
        : ScanStatus.notFound;
    return ScanResult(
      status: validatedStatus,
      matchedProductIds: matches,
      ambiguousCandidates: candidates,
      confidence: confidence,
      detectedDescription: detectedDescription,
    );
  }
}

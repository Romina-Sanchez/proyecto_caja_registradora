import 'package:caja_registradora/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el conjunto del catálogo de demostración contiene 70 IDs estables', () {
    final ids = DatabaseService.productosDemo70Ids;

    expect(ids, hasLength(70));
    expect(ids.length, ids.toSet().length);
    expect(ids, contains('PROD027'));
    expect(ids, contains('PROD028'));
    expect(ids, isNot(contains('PROD005')));
  });
}
